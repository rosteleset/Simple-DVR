# `SesameDvr.Ingest.FileContract`

Контракт записи и регистрации archive-сегмента в durable индексы.

- Исходник: `lib/sesame_dvr/ingest/file_contract.ex`
- Функций/клауза: 52

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Контракт записи и регистрации archive-сегмента в durable индексы. Документ фиксирует каждую `def`/`defp`/`defmacro` клаузу, её параметры и роль в текущем пайплайне.

## Функции

### line 16: `def archive_root`

```elixir
def archive_root(%Config{} = config) do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся пути и политики.

### line 20: `def archive_camera_path`

```elixir
def archive_camera_path(%Config{} = config, %Camera{name: camera_name}) do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся пути и политики.
- `%Camera{name: camera_name}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 24: `def archive_camera_path`

```elixir
def archive_camera_path(%Config{} = config, camera_name) when is_binary(camera_name) do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся пути и политики.
- `camera_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 28: `def producer_root`

```elixir
def producer_root(%Config{} = config, %Camera{}) do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся пути и политики.
- `%Camera{}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 32: `def producer_camera_path`

```elixir
def producer_camera_path(%Config{} = config, %Camera{} = camera) do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся пути и политики.
- `%Camera{}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 36: `def archive_segment_path`

```elixir
def archive_segment_path(%Config{} = config, %Camera{} = camera, unix_ms) when is_integer(unix_ms) and unix_ms >= 0 do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся пути и политики.
- `%Camera{}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `unix_ms`.

### line 43: `def archive_segment_target`

```elixir
def archive_segment_target(%Config{} = config, %Camera{name: camera_name}, unix_ms, opts \\ []) when is_binary(camera_name) and is_integer(unix_ms) and unix_ms >= 0 do
```

**Роль.** строит target path/volume/tmp path для archive segment.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся пути и политики.
- `%Camera{name: camera_name}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `unix_ms`.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 54: `defp archive_segment_target_for_volume`

```elixir
defp archive_segment_target_for_volume( camera_name, unix_ms, %Volume{} = volume, %{relative: relative, hour_key: hour_key, filename: filename}, opts ) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `camera_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `unix_ms`.
- `%Volume{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%Volume{} = volume`.
- `%{relative: relative, hour_key: hour_key, filename: filename}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{relative: relative, hour_key: hour_key, filename: filename}`.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 84: `def commit_archive_segment`

```elixir
def commit_archive_segment(target, opts \\ []) when is_map(target) do
```

**Роль.** фиксирует уже записанный segment и запускает регистрацию.

**Параметры.**

- `target` - target archive segment с volume/path/metadata.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 99: `defp record_committed_archive_segment`

```elixir
defp record_committed_archive_segment(%{ camera: camera_name, segment_path: path, unix_ms: unix_ms })
```

**Роль.** записывает счётчики/метрики/trace в state или registry.

**Параметры.**

- `%{ camera: camera_name, segment_path: path, unix_ms: unix_ms }` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 108: `defp record_committed_archive_segment`

```elixir
defp record_committed_archive_segment(_target), do: :ok
```

**Роль.** записывает счётчики/метрики/trace в state или registry.

**Параметры.**

- `target` - target archive segment с volume/path/metadata.

### line 110: `def write_archive_segment`

```elixir
def write_archive_segment(target, data, opts \\ []) when is_map(target) do
```

**Роль.** пишет данные сегмента в staging/final location.

**Параметры.**

- `target` - target archive segment с volume/path/metadata.
- `data` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `data`.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 122: `def copy_archive_segment`

```elixir
def copy_archive_segment(target, source_path, opts \\ []) when is_map(target) and is_binary(source_path) do
```

**Роль.** копирует сегмент из source path в archive target.

**Параметры.**

- `target` - target archive segment с volume/path/metadata.
- `source_path` - путь к файлу или директории archive/staging.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 136: `def move_archive_segment`

```elixir
def move_archive_segment(target, source_path, opts \\ []) when is_map(target) and is_binary(source_path) do
```

**Роль.** перемещает staged segment в archive target.

**Параметры.**

- `target` - target archive segment с volume/path/metadata.
- `source_path` - путь к файлу или директории archive/staging.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 150: `def register_archive_segment`

```elixir
def register_archive_segment(%{volume: %Volume{}} = target, opts \\ []) do
```

**Роль.** регистрирует один сегмент в HourIndex/SegmentIndex.

**Параметры.**

- `%{volume: %Volume{}}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{volume: %Volume{}} = target`.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 154: `def register_archive_segments`

```elixir
def register_archive_segments(registrations, opts \\ []) when is_list(registrations) do
```

**Роль.** батчит регистрацию нескольких сегментов.

**Параметры.**

- `registrations` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 169: `def flush_archive_catalog_updates`

```elixir
def flush_archive_catalog_updates(catalog_updates) when is_list(catalog_updates) do
```

**Роль.** передаёт catalog updates в downstream materialization.

**Параметры.**

- `catalog_updates` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 174: `def flush_archive_catalog_updates_with_stats`

```elixir
def flush_archive_catalog_updates_with_stats(catalog_updates) when is_list(catalog_updates) do
```

**Роль.** публичная функция модуля, используемая другими подсистемами SesameDVR.

**Параметры.**

- `catalog_updates` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 178: `defp empty_archive_hierarchy_stats`

```elixir
defp empty_archive_hierarchy_stats do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 199: `defp archive_hierarchy_cache_stats`

```elixir
defp archive_hierarchy_cache_stats(catalog_updates) when is_list(catalog_updates) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `catalog_updates` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 215: `defp catalog_update_camera_key`

```elixir
defp catalog_update_camera_key(%{target: %{volume_id: volume_id, camera: camera}}) when is_binary(volume_id) and is_binary(camera), do: {volume_id, camera}
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `%{target: %{volume_id: volume_id, camera: camera}}` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.

### line 219: `defp catalog_update_camera_key`

```elixir
defp catalog_update_camera_key(_update), do: nil
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `update` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_update`.

### line 221: `defp register_archive_segment_groups`

```elixir
defp register_archive_segment_groups(grouped) when is_map(grouped) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `grouped` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `grouped`.

### line 231: `defp register_archive_segment_group`

```elixir
defp register_archive_segment_group( [%{target: %{volume: %Volume{} = volume} = target} | _] = registrations ) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `[%{target: %{volume: %Volume{}` - target archive segment с volume/path/metadata.

### line 277: `defp catalog_hour_index`

```elixir
defp catalog_hour_index(hour_index) when is_map(hour_index) do
```

**Роль.** работает с catalog update key/count/flush состоянием.

**Параметры.**

- `hour_index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `hour_index`.

### line 285: `defp index_opts`

```elixir
defp index_opts([registration | _registrations]) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `[registration | _registrations]` - пачка элементов очереди, которые обрабатываются или переотправляются вместе.

### line 289: `defp normalize_archive_registration`

```elixir
defp normalize_archive_registration({target, target_opts}, opts) when is_map(target) and is_list(target_opts) do
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `{target, target_opts}` - keyword/options map, задающий поведение операции или runtime настройки.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 300: `defp normalize_archive_registration`

```elixir
defp normalize_archive_registration(target, opts) when is_map(target) do
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `target` - target archive segment с volume/path/metadata.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 304: `defp maybe_register_archive_segment`

```elixir
defp maybe_register_archive_segment(target, opts) do
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `target` - target archive segment с volume/path/metadata.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 312: `defp segment_metadata`

```elixir
defp segment_metadata(target, opts) do
```

**Роль.** собирает durable metadata сегмента для индексов.

**Параметры.**

- `target` - target archive segment с volume/path/metadata.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 328: `defp maybe_put_self_initializing_mp4_info`

```elixir
defp maybe_put_self_initializing_mp4_info(%{layout: :archive_fmp4} = metadata, %{ segment_path: segment_path })
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `%{layout: :archive_fmp4}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{layout: :archive_fmp4} = metadata`.
- `%{ segment_path: segment_path }` - путь к файлу или директории archive/staging.

### line 351: `defp maybe_put_self_initializing_mp4_info`

```elixir
defp maybe_put_self_initializing_mp4_info(metadata, _target), do: metadata
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `metadata` - metadata сегмента или native writer, влияющая на индексацию/cleanup.
- `target` - target archive segment с volume/path/metadata.

### line 353: `defp self_initializing_mp4_info_present`

```elixir
defp self_initializing_mp4_info_present?(%{ init_byterange: init_byterange, segment_byterange: segment_byterange })
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?(%{ init_byterange: init_byterange, segment_byterange: segment_byterange })` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `?(%{ init_byterange: init_byterange, segment_byterange: segment_byterange })`.

### line 360: `defp self_initializing_mp4_info_present`

```elixir
defp self_initializing_mp4_info_present?(_metadata), do: false
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?(_metadata)` - metadata сегмента или native writer, влияющая на индексацию/cleanup.

### line 362: `defp maybe_put_mp4_info`

```elixir
defp maybe_put_mp4_info(metadata, _key, nil), do: metadata
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `metadata` - metadata сегмента или native writer, влияющая на индексацию/cleanup.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_key`.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `nil`.

### line 364: `defp maybe_put_mp4_info`

```elixir
defp maybe_put_mp4_info(metadata, key, value), do: Map.put(metadata, key, value)
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `metadata` - metadata сегмента или native writer, влияющая на индексацию/cleanup.
- `key` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `key`.
- `value` - входное значение, которое нормализуется или проверяется.

### line 366: `defp maybe_put_mp4_duration`

```elixir
defp maybe_put_mp4_duration(metadata, %{duration: duration}) when is_number(duration) and duration > 0 do
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `metadata` - metadata сегмента или native writer, влияющая на индексацию/cleanup.
- `%{duration: duration}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%{duration: duration}`.

### line 373: `defp maybe_put_mp4_duration`

```elixir
defp maybe_put_mp4_duration(metadata, _info), do: metadata
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `metadata` - metadata сегмента или native writer, влияющая на индексацию/cleanup.
- `info` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_info`.

### line 375: `defp write_volume`

```elixir
defp write_volume(%Config{} = config, camera_name, opts) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `%Config{}` - конфигурация DVR/storage, из которой берутся пути и политики.
- `camera_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 391: `defp select_runtime_volume`

```elixir
defp select_runtime_volume(config, camera_name, opts) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `config` - конфигурация DVR/storage, из которой берутся пути и политики.
- `camera_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 395: `defp normalize_volume_result`

```elixir
defp normalize_volume_result(%Volume{} = volume), do: {:ok, volume}
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `%Volume{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `%Volume{} = volume`.

### line 396: `defp normalize_volume_result`

```elixir
defp normalize_volume_result({:ok, %Volume{} = volume}), do: {:ok, volume}
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `{:ok, %Volume{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `{:ok, %Volume{} = volume}`.

### line 397: `defp normalize_volume_result`

```elixir
defp normalize_volume_result({:ok, %Volume{} = volume, _status}), do: {:ok, volume}
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `{:ok, %Volume{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `{:ok, %Volume{} = volume, _status}`.

### line 398: `defp normalize_volume_result`

```elixir
defp normalize_volume_result({:error, _reason} = error), do: error
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `{:error, _reason}` - причина ошибки, остановки или fallback-сценария.

### line 399: `defp normalize_volume_result`

```elixir
defp normalize_volume_result(nil), do: {:error, :no_writable_volume}
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `nil`.

### line 400: `defp normalize_volume_result`

```elixir
defp normalize_volume_result(_other), do: {:error, :no_writable_volume}
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_other`.

### line 402: `defp multi_volume`

```elixir
defp multi_volume?(%Config{} = config) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `?(%Config{}` - конфигурация DVR/storage, из которой берутся пути и политики.

### line 406: `defp ensure_target_directory`

```elixir
defp ensure_target_directory(%{segment_path: segment_path}) when is_binary(segment_path) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `%{segment_path: segment_path}` - путь к файлу или директории archive/staging.

### line 410: `defp ensure_target_absent`

```elixir
defp ensure_target_absent(%{segment_path: segment_path}) when is_binary(segment_path) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `%{segment_path: segment_path}` - путь к файлу или директории archive/staging.

### line 418: `defp tmp_path`

```elixir
defp tmp_path(hour_path, filename, opts) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `hour_path` - путь к файлу или директории archive/staging.
- `filename` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `filename`.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 427: `defp stage_archive_source`

```elixir
defp stage_archive_source(source_path, tmp_path) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `source_path` - путь к файлу или директории archive/staging.
- `tmp_path` - путь к файлу или директории archive/staging.

### line 442: `defp cleanup_failed_stage`

```elixir
defp cleanup_failed_stage(source_path, tmp_path) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `source_path` - путь к файлу или директории archive/staging.
- `tmp_path` - путь к файлу или директории archive/staging.
