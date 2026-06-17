# `SesameDvr.Storage.PreviewHourIndex`

HourIndex-подобный индекс preview artifacts по часам.

- Исходник: `lib/sesame_dvr/storage/preview_hour_index.ex`
- Функций/клауза: 33

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

HourIndex-подобный индекс preview artifacts по часам. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в storage/index pipeline.

## Функции

### line 17: `def filename`

```elixir
def filename(opts \\ []), do: filename_for_writer_id(Keyword.get(opts, :writer_id))
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 19: `def path`

```elixir
def path(preview_dir, opts \\ []) when is_binary(preview_dir) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 23: `def paths`

```elixir
def paths(preview_dir) when is_binary(preview_dir) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 33: `def load`

```elixir
def load(preview_dir, opts \\ []) when is_binary(preview_dir) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 49: `def save`

```elixir
def save(preview_dir, index, opts \\ []) when is_binary(preview_dir) and is_map(index) do
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 75: `def build`

```elixir
def build(%Volume{} = volume, camera_name, hour_key, preview_dir, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_key` - hour key/path или hour-level summary/delta.
- `preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 102: `def rebuild`

```elixir
def rebuild(%Volume{} = volume, camera_name, hour_key, preview_dir, opts \\ []) do
```

**Роль.** выполняет repair/rebuild/migration шаг для catalog/index данных.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_key` - hour key/path или hour-level summary/delta.
- `preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 112: `def upsert_preview`

```elixir
def upsert_preview(%Volume{} = volume, camera_name, hour_key, preview_path, attrs, opts \\ [])
```

**Роль.** публичная функция модуля, используемая storage/catalog pipeline.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `camera_name` - имя камеры, camera summary или camera-level ключ.
- `hour_key` - hour key/path или hour-level summary/delta.
- `preview_path` - путь к index/artifact файлу или каталогу.
- `attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 167: `defp raw_io_opts`

```elixir
defp raw_io_opts(opts, volume) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.
- `volume` - storage volume, volume id/root или volume-level key.

### line 173: `defp preview_entry_from_filename`

```elixir
defp preview_entry_from_filename(%Volume{} = volume, preview_dir, filename) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `filename` - имя или путь файла индекса/artifact.

### line 198: `defp preview_entry`

```elixir
defp preview_entry(%Volume{} = volume, preview_path, attrs) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `volume` - storage volume, volume id/root или volume-level key.
- `preview_path` - путь к index/artifact файлу или каталогу.
- `attrs` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 220: `defp preview_same_identity`

```elixir
defp preview_same_identity?(left, right) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `?(left, right) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 225: `defp preview_format`

```elixir
defp preview_format("mp4"), do: {:ok, :mp4}
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `"mp4"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 226: `defp preview_format`

```elixir
defp preview_format("jpg"), do: {:ok, :jpg}
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `"jpg"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 227: `defp preview_format`

```elixir
defp preview_format(_extension), do: :error
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_extension` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 229: `defp counts_by_format`

```elixir
defp counts_by_format(previews) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `previews` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 236: `defp latest_by_format`

```elixir
defp latest_by_format(previews) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `previews` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 244: `defp previews_from_unix_ms`

```elixir
defp previews_from_unix_ms(previews) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `previews` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 248: `defp previews_to_unix_ms`

```elixir
defp previews_to_unix_ms(previews) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `previews` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 252: `defp merge_loaded_indexes`

```elixir
defp merge_loaded_indexes(loaded_indexes, _opts) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `loaded_indexes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 276: `defp preview_index_term_path`

```elixir
defp preview_index_term_path?(path) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `?(path) do` - путь к index/artifact файлу или каталогу.

### line 283: `defp index_path_sort_key`

```elixir
defp index_path_sort_key(path) do
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `path` - путь к index/artifact файлу или каталогу.

### line 290: `defp load_index_path`

```elixir
defp load_index_path(index_path, opts) do
```

**Роль.** читает данные индекса/cache/store и нормализует результат.

**Параметры.**

- `index_path` - путь к index/artifact файлу или каталогу.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 311: `defp validate`

```elixir
defp validate(%{previews: previews}) when is_list(previews), do: :ok
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 312: `defp validate`

```elixir
defp validate(_index), do: :error
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `_index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 314: `defp filename_for_writer_id`

```elixir
defp filename_for_writer_id(writer_id), do: IndexNaming.filename(@filename, @filename_prefix, @filename_suffix, writer_id)
```

**Роль.** строит стабильное имя или путь storage/index файла.

**Параметры.**

- `writer_id` - ключ или идентификатор записи/задачи/индекса.

### line 317: `defp encode`

```elixir
defp encode(index, compression_level)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `compression_level` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 321: `defp encode`

```elixir
defp encode(index, _compression_level), do: :erlang.term_to_binary(index)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_compression_level` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 323: `defp write_tmp_index`

```elixir
defp write_tmp_index(preview_dir, tmp_path, payload, opts) do
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `tmp_path` - путь к index/artifact файлу или каталогу.
- `payload` - payload/index data, сериализуемые или записываемые на диск.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 333: `defp write_tmp_index_assuming_dir`

```elixir
defp write_tmp_index_assuming_dir(preview_dir, tmp_path, payload, opts) do
```

**Роль.** записывает или сбрасывает накопленные изменения на диск/cache.

**Параметры.**

- `preview_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `tmp_path` - путь к index/artifact файлу или каталогу.
- `payload` - payload/index data, сериализуемые или записываемые на диск.
- `opts` - keyword/options map с режимами чтения, записи, кеширования или runtime flags.

### line 348: `defp decode`

```elixir
defp decode(body) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 357: `defp safe_ls`

```elixir
defp safe_ls(path) do
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `path` - путь к index/artifact файлу или каталогу.

### line 364: `defp drop_nil_values`

```elixir
defp drop_nil_values(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)
```

**Роль.** внутренний helper модуля для обработки catalog/index состояния.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
