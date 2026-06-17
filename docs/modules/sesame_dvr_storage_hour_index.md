# `SesameDvr.Storage.HourIndex`

Логическая модель hour index: загрузка, summary, merge/upsert/delete сегментов и legacy/hidx compatibility.

- Исходник: `lib/sesame_dvr/storage/hour_index.ex`
- Функций/клауза: 212

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Логическая модель hour index: загрузка, summary, merge/upsert/delete сегментов и legacy/hidx compatibility. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и её роль в storage pipeline.

## Функции

### line 28: `def filename`

```elixir
def filename, do: @filename
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.** Нет явных параметров.

### line 30: `def filename`

```elixir
def filename(opts) when is_list(opts), do: filename_for_writer_id(Keyword.get(opts, :hour_index_writer_id))
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 33: `def path`

```elixir
def path(hour_path) when is_binary(hour_path), do: Path.join(hour_path, @filename)
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.

### line 35: `def path`

```elixir
def path(hour_path, opts) when is_binary(hour_path) and is_list(opts) do
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 39: `def hidx_path`

```elixir
def hidx_path(hour_path, opts \\ []) when is_binary(hour_path) and is_list(opts) do
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 45: `def paths`

```elixir
def paths(hour_path) when is_binary(hour_path), do: index_paths(hour_path)
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.

### line 47: `def writer_id_for_volume`

```elixir
def writer_id_for_volume(volume), do: IndexNaming.writer_id_for_volume(volume)
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `volume` - storage volume, volume id или volume-related status/cursor.

### line 49: `def load`

```elixir
def load(hour_path, opts \\ []) when is_binary(hour_path) do
```

**Роль.** читает full HourIndex из `.hidx` или legacy `.term`.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 96: `def load_summary`

```elixir
def load_summary(hour_path, opts \\ []) when is_binary(hour_path) do
```

**Роль.** читает summary HourIndex без full segment scan, когда возможно.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 129: `def repair_summary_from_segments`

```elixir
def repair_summary_from_segments(hour_path, opts \\ []) when is_binary(hour_path) do
```

**Роль.** перестраивает summary по сегментам часа.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 141: `def save`

```elixir
def save(hour_path, index, opts \\ []) when is_binary(hour_path) and is_map(index) do
```

**Роль.** сохраняет HourIndex в основной durable формат.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `index` - структура индекса или путь к index-файлу.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 156: `defp filename_for_writer_id`

```elixir
defp filename_for_writer_id(nil), do: @filename
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.

### line 157: `defp filename_for_writer_id`

```elixir
defp filename_for_writer_id(""), do: @filename
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `""` - аргумент функции; конкретный смысл задаётся pattern match/guard `""`.

### line 159: `defp filename_for_writer_id`

```elixir
defp filename_for_writer_id(writer_id), do: IndexNaming.filename(@filename, @filename_prefix, @filename_suffix, writer_id)
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `writer_id`.

### line 162: `defp hidx_estimated_bytes`

```elixir
defp hidx_estimated_bytes(%{segments: segments}) when is_list(segments) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{segments: segments}` - segment entry/list, который читается, кодируется или мержится.

### line 169: `defp hidx_estimated_bytes`

```elixir
defp hidx_estimated_bytes(_index), do: 8_192
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.

### line 171: `defp hidx_append_estimated_bytes`

```elixir
defp hidx_append_estimated_bytes(segments) when is_list(segments) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segments` - segment entry/list, который читается, кодируется или мержится.

### line 177: `defp hidx_prefix_trim_estimated_bytes`

```elixir
defp hidx_prefix_trim_estimated_bytes, do: 128
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.** Нет явных параметров.

### line 179: `defp maybe_enqueue_legacy_term_delete`

```elixir
defp maybe_enqueue_legacy_term_delete(_index_path, false), do: :ok
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `index_path` - структура индекса или путь к index-файлу.
- `false` - аргумент функции; конкретный смысл задаётся pattern match/guard `false`.

### line 181: `defp maybe_enqueue_legacy_term_delete`

```elixir
defp maybe_enqueue_legacy_term_delete(index_path, true) when is_binary(index_path) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `index_path` - структура индекса или путь к index-файлу.
- `true` - аргумент функции; конкретный смысл задаётся pattern match/guard `true`.

### line 191: `defp index_paths`

```elixir
defp index_paths(hour_path, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 206: `defp writer_only_index_paths`

```elixir
defp writer_only_index_paths(hour_path, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 215: `defp exact_index_paths_unchecked`

```elixir
defp exact_index_paths_unchecked(paths, hour_path) when is_list(paths) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `paths` - filesystem path/root, используемый для чтения или записи storage data.
- `hour_path` - hour path/hour key или данные HourIndex.

### line 227: `defp exact_index_paths`

```elixir
defp exact_index_paths(paths, hour_path) when is_list(paths) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `paths` - filesystem path/root, используемый для чтения или записи storage data.
- `hour_path` - hour path/hour key или данные HourIndex.

### line 241: `defp existing_index_path?`

```elixir
defp existing_index_path?(path), do: RawFileIO.regular?(path)
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 243: `defp index_paths`

```elixir
defp index_paths(hour_path) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.

### line 252: `defp with_hidx_sibling`

```elixir
defp with_hidx_sibling(path) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 267: `defp with_hidx_sibling_unchecked`

```elixir
defp with_hidx_sibling_unchecked(path) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 277: `defp prefer_hidx_paths`

```elixir
defp prefer_hidx_paths(paths) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `paths` - filesystem path/root, используемый для чтения или записи storage data.

### line 288: `defp logical_index_path_key`

```elixir
defp logical_index_path_key(path) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 296: `defp hour_index_path?`

```elixir
defp hour_index_path?(path) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 300: `defp hour_index_term_path?`

```elixir
defp hour_index_term_path?(path) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 307: `defp hour_index_hidx_path?`

```elixir
defp hour_index_hidx_path?(path) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 315: `defp index_path_sort_key`

```elixir
defp index_path_sort_key(path) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 325: `defp load_first_writer_index`

```elixir
defp load_first_writer_index([], _opts), do: :error
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 327: `defp load_first_writer_index`

```elixir
defp load_first_writer_index([index_path | rest], opts) do
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `[index_path | rest]` - структура индекса или путь к index-файлу.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 334: `defp load_index_path`

```elixir
defp load_index_path(index_path, opts \\ []) do
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `index_path` - структура индекса или путь к index-файлу.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 341: `defp load_index_path_from_disk`

```elixir
defp load_index_path_from_disk(index_path, opts) do
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `index_path` - структура индекса или путь к index-файлу.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 364: `defp load_summary_index_path`

```elixir
defp load_summary_index_path(index_path, opts) do
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `index_path` - структура индекса или путь к index-файлу.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 376: `defp load_summary_index_path_from_full_term`

```elixir
defp load_summary_index_path_from_full_term(index_path, opts) do
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `index_path` - структура индекса или путь к index-файлу.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 386: `defp load_framed_summary`

```elixir
defp load_framed_summary(index_path) do
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `index_path` - структура индекса или путь к index-файлу.

### line 400: `defp read_framed_summary`

```elixir
defp read_framed_summary(file) do
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `file` - аргумент функции; конкретный смысл задаётся pattern match/guard `file`.

### line 418: `defp read_framed_summary_header`

```elixir
defp read_framed_summary_header(_file, header_bytes) when not is_integer(header_bytes) or header_bytes <= 0, do: :error
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `file` - аргумент функции; конкретный смысл задаётся pattern match/guard `_file`.
- `header_bytes` - числовой размер/offset/лимит для бинарного формата или IO.

### line 422: `defp read_framed_summary_header`

```elixir
defp read_framed_summary_header(file, header_bytes) do
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `file` - аргумент функции; конкретный смысл задаётся pattern match/guard `file`.
- `header_bytes` - числовой размер/offset/лимит для бинарного формата или IO.

### line 437: `defp load_summary_from_full_index`

```elixir
defp load_summary_from_full_index(hour_path, opts) do
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 444: `defp needs_full_index_merge_for_summary?`

```elixir
defp needs_full_index_merge_for_summary?(index_paths, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index_paths` - структура индекса или путь к index-файлу.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 448: `defp hydrate_loaded_summary`

```elixir
defp hydrate_loaded_summary(%{summary: summary} = index, _opts) when is_map(summary), do: index
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{summary: summary}` - summary hour/camera данных без полного списка сегментов.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 450: `defp hydrate_loaded_summary`

```elixir
defp hydrate_loaded_summary(%{segments: segments} = index, opts) when is_list(segments), do: put_computed_summary(index, opts)
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{segments: segments}` - segment entry/list, который читается, кодируется или мержится.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 453: `defp hydrate_loaded_summary`

```elixir
defp hydrate_loaded_summary(index, _opts), do: index
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 455: `defp put_computed_summary`

```elixir
defp put_computed_summary(%{segments: segments} = index, opts) when is_list(segments) do
```

**Роль.** обновляет map/cache/state новым значением.

**Параметры.**

- `%{segments: segments}` - segment entry/list, который читается, кодируется или мержится.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 462: `defp maybe_save_repaired_summary`

```elixir
defp maybe_save_repaired_summary(hour_path, _index, repaired, opts) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `index` - структура индекса или путь к index-файлу.
- `repaired` - аргумент функции; конкретный смысл задаётся pattern match/guard `repaired`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 471: `defp cached_writer_index`

```elixir
defp cached_writer_index(index_path, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index_path` - структура индекса или путь к index-файлу.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 499: `defp maybe_cache_writer_index`

```elixir
defp maybe_cache_writer_index(index_path, index, opts) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `index_path` - структура индекса или путь к index-файлу.
- `index` - структура индекса или путь к index-файлу.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 512: `defp writer_cache_enabled?`

```elixir
defp writer_cache_enabled?(opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 516: `defp writer_cache`

```elixir
defp writer_cache do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 523: `defp writer_cache_ttl_ms`

```elixir
defp writer_cache_ttl_ms(opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 530: `defp writer_cache_max_entries`

```elixir
defp writer_cache_max_entries(opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 537: `defp prune_writer_cache`

```elixir
defp prune_writer_cache(cache, now, ttl_ms, max_entries) do
```

**Роль.** очищает cache/table от expired/лишних entries.

**Параметры.**

- `cache` - аргумент функции; конкретный смысл задаётся pattern match/guard `cache`.
- `now` - аргумент функции; конкретный смысл задаётся pattern match/guard `now`.
- `ttl_ms` - временной параметр в миллисекундах.
- `max_entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `max_entries`.

### line 553: `defp merge_loaded_indexes`

```elixir
defp merge_loaded_indexes(hour_path, loaded_indexes, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `loaded_indexes` - структура индекса или путь к index-файлу.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 571: `defp maybe_repair_missing_generation`

```elixir
defp maybe_repair_missing_generation(index, _hour_path, _opts) when not is_map(index), do: {:ok, index}
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 574: `defp maybe_repair_missing_generation`

```elixir
defp maybe_repair_missing_generation(%{generation: generation} = index, _hour_path, _opts) when is_integer(generation), do: {:ok, index}
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `%{generation: generation}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{generation: generation} = index`.
- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 578: `defp maybe_repair_missing_generation`

```elixir
defp maybe_repair_missing_generation(index, hour_path, opts) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 597: `defp read_repair_missing_generation?`

```elixir
defp read_repair_missing_generation?(opts) do
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 601: `defp valid_generation?`

```elixir
defp valid_generation?(%{generation: generation}) when is_integer(generation), do: true
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{generation: generation}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{generation: generation}`.

### line 602: `defp valid_generation?`

```elixir
defp valid_generation?(_index), do: false
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.

### line 604: `defp normalize_loaded_index`

```elixir
defp normalize_loaded_index(hour_path, %{segments: segments} = index, opts) when is_list(segments) do
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `%{segments: segments}` - segment entry/list, который читается, кодируется или мержится.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 631: `defp normalize_loaded_index`

```elixir
defp normalize_loaded_index(_hour_path, index, _opts), do: index
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `index` - структура индекса или путь к index-файлу.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 633: `defp summary_index`

```elixir
defp summary_index(index) when is_map(index) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.

### line 650: `defp deleted_filenames`

```elixir
defp deleted_filenames(indexes) when is_list(indexes) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `indexes` - структура индекса или путь к index-файлу.

### line 656: `defp deleted_filenames`

```elixir
defp deleted_filenames(%{deleted_filenames: filenames}) when is_list(filenames) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{deleted_filenames: filenames}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{deleted_filenames: filenames}`.

### line 662: `defp deleted_filenames`

```elixir
defp deleted_filenames(%{deleted_filenames: %MapSet{} = filenames}), do: filenames
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{deleted_filenames: %MapSet{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{deleted_filenames: %MapSet{} = filenames}`.

### line 663: `defp deleted_filenames`

```elixir
defp deleted_filenames(_index), do: MapSet.new()
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.

### line 665: `defp reject_deleted_filenames`

```elixir
defp reject_deleted_filenames(segments, deleted) when is_list(segments) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segments` - segment entry/list, который читается, кодируется или мержится.
- `deleted` - аргумент функции; конкретный смысл задаётся pattern match/guard `deleted`.

### line 673: `defp compatible_indexes`

```elixir
defp compatible_indexes(indexes) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `indexes` - структура индекса или путь к index-файлу.

### line 686: `defp merge_indexes`

```elixir
defp merge_indexes(hour_path, indexes, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `indexes` - структура индекса или путь к index-файлу.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 714: `defp merge_index_segments`

```elixir
defp merge_index_segments(segments) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segments` - segment entry/list, который читается, кодируется или мержится.

### line 724: `defp valid_segment?`

```elixir
defp valid_segment?(%{filename: filename, unix: unix}) when is_binary(filename) and is_integer(unix), do: true
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{filename: filename, unix: unix}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{filename: filename, unix: unix}`.

### line 728: `defp valid_segment?`

```elixir
defp valid_segment?(_segment), do: false
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segment` - segment entry/list, который читается, кодируется или мержится.

### line 730: `defp richer_segment`

```elixir
defp richer_segment(left, right) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `left` - аргумент функции; конкретный смысл задаётся pattern match/guard `left`.
- `right` - аргумент функции; конкретный смысл задаётся pattern match/guard `right`.

### line 734: `defp segment_metadata_score`

```elixir
defp segment_metadata_score(segment) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segment` - segment entry/list, который читается, кодируется или мержится.

### line 747: `defp existing_segments`

```elixir
defp existing_segments(segments, hour_path) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segments` - segment entry/list, который читается, кодируется или мержится.
- `hour_path` - hour path/hour key или данные HourIndex.

### line 753: `defp maybe_validate_existing_segments`

```elixir
defp maybe_validate_existing_segments(segments, hour_path, opts) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `segments` - segment entry/list, который читается, кодируется или мержится.
- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 761: `defp index_generation`

```elixir
defp index_generation(%{generation: generation}) when is_integer(generation), do: generation
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{generation: generation}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{generation: generation}`.

### line 763: `defp index_generation`

```elixir
defp index_generation(%{updated_at_unix: updated_at}) when is_integer(updated_at), do: updated_at
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{updated_at_unix: updated_at}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{updated_at_unix: updated_at}`.

### line 766: `defp index_generation`

```elixir
defp index_generation(_index), do: 0
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.

### line 768: `defp max_generation`

```elixir
defp max_generation(indexes), do: indexes |> Enum.map(&index_generation/1) |> Enum.max(fn -> 0 end)
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `indexes` - структура индекса или путь к index-файлу.

### line 771: `defp min_created_at`

```elixir
defp min_created_at(indexes) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `indexes` - структура индекса или путь к index-файлу.

### line 778: `defp max_updated_at`

```elixir
defp max_updated_at(indexes) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `indexes` - структура индекса или путь к index-файлу.

### line 785: `def ensure`

```elixir
def ensure(camera, hour_key, hour_path, opts \\ []) do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `camera` - имя камеры или camera-level ключ.
- `hour_key` - hour path/hour key или данные HourIndex.
- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 800: `def ensure_summary`

```elixir
def ensure_summary(camera, hour_key, hour_path, opts \\ []) do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `camera` - имя камеры или camera-level ключ.
- `hour_key` - hour path/hour key или данные HourIndex.
- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 815: `defp ensure_rebuild`

```elixir
defp ensure_rebuild(camera, hour_key, hour_path, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `camera` - имя камеры или camera-level ключ.
- `hour_key` - hour path/hour key или данные HourIndex.
- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 823: `defp ensure_summary_rebuild`

```elixir
defp ensure_summary_rebuild(camera, hour_key, hour_path, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `camera` - имя камеры или camera-level ключ.
- `hour_key` - hour path/hour key или данные HourIndex.
- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 833: `defp read_only?`

```elixir
defp read_only?(opts) do
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 837: `defp force_rebuild?`

```elixir
defp force_rebuild?(opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 842: `def rebuild`

```elixir
def rebuild(camera, hour_key, hour_path, opts \\ []) when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `camera` - имя камеры или camera-level ключ.
- `hour_key` - hour path/hour key или данные HourIndex.
- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 853: `def delete_segments`

```elixir
def delete_segments(camera, hour_key, hour_path, filenames, opts \\ []) when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) and is_list(filenames) do
```

**Роль.** удаляет выбранные сегменты из HourIndex.

**Параметры.**

- `camera` - имя камеры или camera-level ключ.
- `hour_key` - hour path/hour key или данные HourIndex.
- `hour_path` - hour path/hour key или данные HourIndex.
- `filenames` - аргумент функции; конкретный смысл задаётся pattern match/guard `filenames`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 888: `def delete_segments_from_index`

```elixir
def delete_segments_from_index(camera, hour_key, hour_path, index, filenames, opts \\ []) when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) and is_map(index) and is_list(filenames) do
```

**Роль.** удаляет данные из cache/index/state или готовит deletion.

**Параметры.**

- `camera` - имя камеры или camera-level ключ.
- `hour_key` - hour path/hour key или данные HourIndex.
- `hour_path` - hour path/hour key или данные HourIndex.
- `index` - структура индекса или путь к index-файлу.
- `filenames` - аргумент функции; конкретный смысл задаётся pattern match/guard `filenames`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 924: `def upsert_segment`

```elixir
def upsert_segment(camera, hour_key, hour_path, segment_attrs, opts \\ []) when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) and is_map(segment_attrs) do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `camera` - имя камеры или camera-level ключ.
- `hour_key` - hour path/hour key или данные HourIndex.
- `hour_path` - hour path/hour key или данные HourIndex.
- `segment_attrs` - segment entry/list, который читается, кодируется или мержится.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 930: `def upsert_segments`

```elixir
def upsert_segments(camera, hour_key, hour_path, segment_attrs_list, opts \\ []) when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) and is_list(segment_attrs_list) do
```

**Роль.** добавляет/обновляет сегменты в HourIndex.

**Параметры.**

- `camera` - имя камеры или camera-level ключ.
- `hour_key` - hour path/hour key или данные HourIndex.
- `hour_path` - hour path/hour key или данные HourIndex.
- `segment_attrs_list` - segment entry/list, который читается, кодируется или мержится.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 949: `def build`

```elixir
def build(camera, hour_key, hour_path, opts \\ []) when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `camera` - имя камеры или camera-level ключ.
- `hour_key` - hour path/hour key или данные HourIndex.
- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 972: `defp upsert_normalized_segments`

```elixir
defp upsert_normalized_segments( camera, hour_key, hour_path, index, segments_to_upsert, opts ) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `camera` - имя камеры или camera-level ключ.
- `hour_key` - hour path/hour key или данные HourIndex.
- `hour_path` - hour path/hour key или данные HourIndex.
- `index` - структура индекса или путь к index-файлу.
- `segments_to_upsert` - segment entry/list, который читается, кодируется или мержится.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 1026: `defp persist_upserted_index`

```elixir
defp persist_upserted_index(hour_path, index, segments_to_upsert, :append, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `index` - структура индекса или путь к index-файлу.
- `segments_to_upsert` - segment entry/list, который читается, кодируется или мержится.
- `:append` - аргумент функции; конкретный смысл задаётся pattern match/guard `:append`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 1055: `defp persist_upserted_index`

```elixir
defp persist_upserted_index(hour_path, index, _segments_to_upsert, _merge_mode, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `index` - структура индекса или путь к index-файлу.
- `segments_to_upsert` - segment entry/list, который читается, кодируется или мержится.
- `merge_mode` - аргумент функции; конкретный смысл задаётся pattern match/guard `_merge_mode`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 1067: `defp delete_segments_from_existing`

```elixir
defp delete_segments_from_existing(existing_segments, filenames) do
```

**Роль.** удаляет данные из cache/index/state или готовит deletion.

**Параметры.**

- `existing_segments` - segment entry/list, который читается, кодируется или мержится.
- `filenames` - аргумент функции; конкретный смысл задаётся pattern match/guard `filenames`.

### line 1083: `defp prefix_delete_segments`

```elixir
defp prefix_delete_segments(existing_segments, filenames) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `existing_segments` - segment entry/list, который читается, кодируется или мержится.
- `filenames` - аргумент функции; конкретный смысл задаётся pattern match/guard `filenames`.

### line 1106: `defp persist_deleted_segments`

```elixir
defp persist_deleted_segments(camera, hour_key, hour_path, index, segments, opts, delete_mode) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `camera` - имя камеры или camera-level ключ.
- `hour_key` - hour path/hour key или данные HourIndex.
- `hour_path` - hour path/hour key или данные HourIndex.
- `index` - структура индекса или путь к index-файлу.
- `segments` - segment entry/list, который читается, кодируется или мержится.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.
- `delete_mode` - аргумент функции; конкретный смысл задаётся pattern match/guard `delete_mode`.

### line 1139: `defp deleted_segment_count`

```elixir
defp deleted_segment_count(%{segments: existing_segments}, segments) when is_list(existing_segments) and is_list(segments) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{segments: existing_segments}` - segment entry/list, который читается, кодируется или мержится.
- `segments` - segment entry/list, который читается, кодируется или мержится.

### line 1144: `defp deleted_segment_count`

```elixir
defp deleted_segment_count(_index, _segments), do: 0
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `segments` - segment entry/list, который читается, кодируется или мержится.

### line 1146: `defp persist_deleted_index`

```elixir
defp persist_deleted_index(hour_path, index, deleted_count, :prefix, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `index` - структура индекса или путь к index-файлу.
- `deleted_count` - аргумент функции; конкретный смысл задаётся pattern match/guard `deleted_count`.
- `:prefix` - аргумент функции; конкретный смысл задаётся pattern match/guard `:prefix`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 1161: `defp persist_deleted_index`

```elixir
defp persist_deleted_index(hour_path, index, _deleted_count, _delete_mode, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `index` - структура индекса или путь к index-файлу.
- `deleted_count` - аргумент функции; конкретный смысл задаётся pattern match/guard `_deleted_count`.
- `delete_mode` - аргумент функции; конкретный смысл задаётся pattern match/guard `_delete_mode`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 1166: `defp ranges_for_deleted_segments`

```elixir
defp ranges_for_deleted_segments(index, hour_key, segments, segment_duration, :prefix) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `hour_key` - hour path/hour key или данные HourIndex.
- `segments` - segment entry/list, который читается, кодируется или мержится.
- `segment_duration` - segment entry/list, который читается, кодируется или мержится.
- `:prefix` - аргумент функции; конкретный смысл задаётся pattern match/guard `:prefix`.

### line 1173: `defp ranges_for_deleted_segments`

```elixir
defp ranges_for_deleted_segments(_index, hour_key, segments, segment_duration, _delete_mode) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `hour_key` - hour path/hour key или данные HourIndex.
- `segments` - segment entry/list, который читается, кодируется или мержится.
- `segment_duration` - segment entry/list, который читается, кодируется или мержится.
- `delete_mode` - аргумент функции; конкретный смысл задаётся pattern match/guard `_delete_mode`.

### line 1177: `defp trim_summary_ranges_for_prefix_delete`

```elixir
defp trim_summary_ranges_for_prefix_delete(_index, []), do: {:ok, []}
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.

### line 1179: `defp trim_summary_ranges_for_prefix_delete`

```elixir
defp trim_summary_ranges_for_prefix_delete(index, [first_segment | _rest]) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `[first_segment | _rest]` - segment entry/list, который читается, кодируется или мержится.

### line 1190: `defp trim_ranges_start`

```elixir
defp trim_ranges_start(ranges, first_from) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `ranges` - аргумент функции; конкретный смысл задаётся pattern match/guard `ranges`.
- `first_from` - аргумент функции; конкретный смысл задаётся pattern match/guard `first_from`.

### line 1204: `defp trim_range_start`

```elixir
defp trim_range_start(%{from: from, duration: duration} = range, first_from) when is_number(from) and is_number(duration) and duration > 0 do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{from: from, duration: duration}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{from: from, duration: duration} = range`.
- `first_from` - аргумент функции; конкретный смысл задаётся pattern match/guard `first_from`.

### line 1220: `defp trim_range_start`

```elixir
defp trim_range_start(_range, _first_from), do: :error
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `range` - аргумент функции; конкретный смысл задаётся pattern match/guard `_range`.
- `first_from` - аргумент функции; конкретный смысл задаётся pattern match/guard `_first_from`.

### line 1222: `defp merge_segments`

```elixir
defp merge_segments(%{segments: existing_segments} = index, segments_to_upsert) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{segments: existing_segments}` - segment entry/list, который читается, кодируется или мержится.
- `segments_to_upsert` - segment entry/list, который читается, кодируется или мержится.

### line 1241: `defp merge_segments`

```elixir
defp merge_segments(_index, segments_to_upsert), do: {segments_to_upsert, :replace}
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `segments_to_upsert` - segment entry/list, который читается, кодируется или мержится.

### line 1243: `defp monotonic_append?`

```elixir
defp monotonic_append?(_index, []), do: true
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.

### line 1245: `defp monotonic_append?`

```elixir
defp monotonic_append?(index, segments_to_upsert) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `segments_to_upsert` - segment entry/list, который читается, кодируется или мержится.

### line 1250: `defp append_after_existing?`

```elixir
defp append_after_existing?(%{segments: []}, _segments_to_upsert), do: true
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{segments: []}` - segment entry/list, который читается, кодируется или мержится.
- `segments_to_upsert` - segment entry/list, который читается, кодируется или мержится.

### line 1252: `defp append_after_existing?`

```elixir
defp append_after_existing?( %{summary: %{to_unix_ms: to_unix_ms}}, [%{unix_ms: first_unix_ms} | _rest] ) when is_integer(to_unix_ms) and is_integer(first_unix_ms) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{summary: %{to_unix_ms: to_unix_ms}}` - summary hour/camera данных без полного списка сегментов.
- `[%{unix_ms: first_unix_ms} | _rest]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[%{unix_ms: first_unix_ms} | _rest]`.

### line 1260: `defp append_after_existing?`

```elixir
defp append_after_existing?(%{segments: existing_segments}, [first_upsert | _rest]) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{segments: existing_segments}` - segment entry/list, который читается, кодируется или мержится.
- `[first_upsert | _rest]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[first_upsert | _rest]`.

### line 1264: `defp sorted_segments?`

```elixir
defp sorted_segments?([]), do: true
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.

### line 1265: `defp sorted_segments?`

```elixir
defp sorted_segments?([_single]), do: true
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `[_single]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[_single]`.

### line 1267: `defp sorted_segments?`

```elixir
defp sorted_segments?(segments) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segments` - segment entry/list, который читается, кодируется или мержится.

### line 1273: `defp ranges_for_upsert`

```elixir
defp ranges_for_upsert(index, hour_key, segments, [segment], :append, segment_duration) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `hour_key` - hour path/hour key или данные HourIndex.
- `segments` - segment entry/list, который читается, кодируется или мержится.
- `[segment]` - segment entry/list, который читается, кодируется или мержится.
- `:append` - аргумент функции; конкретный смысл задаётся pattern match/guard `:append`.
- `segment_duration` - segment entry/list, который читается, кодируется или мержится.

### line 1289: `defp ranges_for_upsert`

```elixir
defp ranges_for_upsert(index, hour_key, segments, segments_to_upsert, :append, segment_duration) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `hour_key` - hour path/hour key или данные HourIndex.
- `segments` - segment entry/list, который читается, кодируется или мержится.
- `segments_to_upsert` - segment entry/list, который читается, кодируется или мержится.
- `:append` - аргумент функции; конкретный смысл задаётся pattern match/guard `:append`.
- `segment_duration` - segment entry/list, который читается, кодируется или мержится.

### line 1312: `defp ranges_for_upsert`

```elixir
defp ranges_for_upsert( _index, hour_key, segments, _segments_to_upsert, _merge_mode, segment_duration ) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `hour_key` - hour path/hour key или данные HourIndex.
- `segments` - segment entry/list, который читается, кодируется или мержится.
- `segments_to_upsert` - segment entry/list, который читается, кодируется или мержится.
- `merge_mode` - аргумент функции; конкретный смысл задаётся pattern match/guard `_merge_mode`.
- `segment_duration` - segment entry/list, который читается, кодируется или мержится.

### line 1323: `defp ranges_for_segments`

```elixir
defp ranges_for_segments(hour_key, segments, segment_duration) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_key` - hour path/hour key или данные HourIndex.
- `segments` - segment entry/list, который читается, кодируется или мержится.
- `segment_duration` - segment entry/list, который читается, кодируется или мержится.

### line 1329: `defp segment_range`

```elixir
defp segment_range(segment, segment_duration) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segment` - segment entry/list, который читается, кодируется или мержится.
- `segment_duration` - segment entry/list, который читается, кодируется или мержится.

### line 1336: `defp segment_duration`

```elixir
defp segment_duration(segment, fallback) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segment` - segment entry/list, который читается, кодируется или мержится.
- `fallback` - аргумент функции; конкретный смысл задаётся pattern match/guard `fallback`.

### line 1343: `defp segment_count_for_upsert`

```elixir
defp segment_count_for_upsert(index, _segments, segments_to_upsert, :append) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `segments` - segment entry/list, который читается, кодируется или мержится.
- `segments_to_upsert` - segment entry/list, который читается, кодируется или мержится.
- `:append` - аргумент функции; конкретный смысл задаётся pattern match/guard `:append`.

### line 1350: `defp segment_count_for_upsert`

```elixir
defp segment_count_for_upsert(_index, _segments, _segments_to_upsert, _merge_mode), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `segments` - segment entry/list, который читается, кодируется или мержится.
- `segments_to_upsert` - segment entry/list, который читается, кодируется или мержится.
- `merge_mode` - аргумент функции; конкретный смысл задаётся pattern match/guard `_merge_mode`.

### line 1352: `def stale?`

```elixir
def stale?(hour_path, %{folder_fingerprint: fingerprint}) when is_map(fingerprint) do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `%{folder_fingerprint: fingerprint}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{folder_fingerprint: fingerprint}`.

### line 1359: `def stale?`

```elixir
def stale?(_hour_path, _index), do: true
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `index` - структура индекса или путь к index-файлу.

### line 1361: `defp build_index`

```elixir
defp build_index(camera, hour_key, hour_path, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `camera` - имя камеры или camera-level ключ.
- `hour_key` - hour path/hour key или данные HourIndex.
- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 1365: `defp maybe_quarantine_invalid_term`

```elixir
defp maybe_quarantine_invalid_term(hour_path, opts) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 1380: `defp quarantine_invalid_term_path`

```elixir
defp quarantine_invalid_term_path(source) do
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `source` - аргумент функции; конкретный смысл задаётся pattern match/guard `source`.

### line 1391: `defp scan_segments`

```elixir
defp scan_segments(_camera, hour_key, hour_path, opts \\ []) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `camera` - имя камеры или camera-level ключ.
- `hour_key` - hour path/hour key или данные HourIndex.
- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 1442: `defp scan_segment`

```elixir
defp scan_segment(hour_key, hour_path, filename, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_key` - hour path/hour key или данные HourIndex.
- `hour_path` - hour path/hour key или данные HourIndex.
- `filename` - аргумент функции; конкретный смысл задаётся pattern match/guard `filename`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 1463: `defp emit_hour_progress`

```elixir
defp emit_hour_progress(opts, update) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.
- `update` - аргумент функции; конкретный смысл задаётся pattern match/guard `update`.

### line 1485: `defp progress_interval_ms`

```elixir
defp progress_interval_ms do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 1494: `defp normalize_progress_interval_ms`

```elixir
defp normalize_progress_interval_ms(value) when is_integer(value), do: max(value, 0)
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1495: `defp normalize_progress_interval_ms`

```elixir
defp normalize_progress_interval_ms(_value), do: @default_progress_interval_ms
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1497: `defp maybe_put_scanned_mp4_info`

```elixir
defp maybe_put_scanned_mp4_info(%{layout: :archive_fmp4} = segment, full_path, opts) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `%{layout: :archive_fmp4}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{layout: :archive_fmp4} = segment`.
- `full_path` - filesystem path/root, используемый для чтения или записи storage data.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 1517: `defp maybe_put_scanned_mp4_info`

```elixir
defp maybe_put_scanned_mp4_info(segment, _full_path, _opts), do: segment
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `segment` - segment entry/list, который читается, кодируется или мержится.
- `full_path` - filesystem path/root, используемый для чтения или записи storage data.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 1519: `defp maybe_put_mp4_info`

```elixir
defp maybe_put_mp4_info(segment, _key, nil), do: segment
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `segment` - segment entry/list, который читается, кодируется или мержится.
- `key` - ключ cache/index/queue lookup.
- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.

### line 1521: `defp maybe_put_mp4_info`

```elixir
defp maybe_put_mp4_info(segment, key, value), do: Map.put(segment, key, value)
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `segment` - segment entry/list, который читается, кодируется или мержится.
- `key` - ключ cache/index/queue lookup.
- `value` - входное значение для нормализации/валидации.

### line 1523: `defp maybe_put_mp4_duration`

```elixir
defp maybe_put_mp4_duration(segment, %{duration: duration}) when is_number(duration) and duration > 0 do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `segment` - segment entry/list, который читается, кодируется или мержится.
- `%{duration: duration}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{duration: duration}`.

### line 1530: `defp maybe_put_mp4_duration`

```elixir
defp maybe_put_mp4_duration(segment, _info), do: segment
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `segment` - segment entry/list, который читается, кодируется или мержится.
- `info` - аргумент функции; конкретный смысл задаётся pattern match/guard `_info`.

### line 1532: `defp entry_from_filename`

```elixir
defp entry_from_filename(nil, filename) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.
- `filename` - аргумент функции; конкретный смысл задаётся pattern match/guard `filename`.

### line 1539: `defp entry_from_filename`

```elixir
defp entry_from_filename(hour_key, filename) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_key` - hour path/hour key или данные HourIndex.
- `filename` - аргумент функции; конкретный смысл задаётся pattern match/guard `filename`.

### line 1543: `defp segment_to_entry`

```elixir
defp segment_to_entry(hour_key, segment) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_key` - hour path/hour key или данные HourIndex.
- `segment` - segment entry/list, который читается, кодируется или мержится.

### line 1559: `defp segment_sort_key`

```elixir
defp segment_sort_key(segment) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segment` - segment entry/list, который читается, кодируется или мержится.

### line 1563: `defp normalize_segment_attrs`

```elixir
defp normalize_segment_attrs(hour_key, hour_path, attrs) do
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `hour_key` - hour path/hour key или данные HourIndex.
- `hour_path` - hour path/hour key или данные HourIndex.
- `attrs` - аргумент функции; конкретный смысл задаётся pattern match/guard `attrs`.

### line 1593: `defp normalize_segment_attrs_list`

```elixir
defp normalize_segment_attrs_list(hour_key, hour_path, segment_attrs_list) do
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `hour_key` - hour path/hour key или данные HourIndex.
- `hour_path` - hour path/hour key или данные HourIndex.
- `segment_attrs_list` - segment entry/list, который читается, кодируется или мержится.

### line 1607: `defp path_basename`

```elixir
defp path_basename(path) when is_binary(path), do: Path.basename(path)
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 1608: `defp path_basename`

```elixir
defp path_basename(_path), do: nil
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 1610: `defp segment_size`

```elixir
defp segment_size(hour_path, filename, attrs) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `filename` - аргумент функции; конкретный смысл задаётся pattern match/guard `filename`.
- `attrs` - аргумент функции; конкретный смысл задаётся pattern match/guard `attrs`.

### line 1620: `defp stat_segment`

```elixir
defp stat_segment(hour_path, filename) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `filename` - аргумент функции; конкретный смысл задаётся pattern match/guard `filename`.

### line 1628: `defp metadata_file_size`

```elixir
defp metadata_file_size(%{size: size}) when is_integer(size) and size > 0, do: size
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{size: size}` - числовой размер/offset/лимит для бинарного формата или IO.

### line 1629: `defp metadata_file_size`

```elixir
defp metadata_file_size(%{"size" => size}) when is_integer(size) and size > 0, do: size
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{"size"` - числовой размер/offset/лимит для бинарного формата или IO.

### line 1631: `defp metadata_file_size`

```elixir
defp metadata_file_size(attrs) when is_map(attrs) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `attrs` - аргумент функции; конкретный смысл задаётся pattern match/guard `attrs`.

### line 1640: `defp metadata_file_size`

```elixir
defp metadata_file_size(_attrs), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `attrs` - аргумент функции; конкретный смысл задаётся pattern match/guard `_attrs`.

### line 1642: `defp byterange_end`

```elixir
defp byterange_end(%{offset: offset, length: length}) when is_integer(offset) and offset >= 0 and is_integer(length) and length > 0 do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{offset: offset, length: length}` - числовой размер/offset/лимит для бинарного формата или IO.

### line 1647: `defp byterange_end`

```elixir
defp byterange_end(%{"offset" => offset, "length" => length}) when is_integer(offset) and offset >= 0 and is_integer(length) and length > 0 do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{"offset"` - числовой размер/offset/лимит для бинарного формата или IO.

### line 1652: `defp byterange_end`

```elixir
defp byterange_end(_byterange), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `byterange` - аргумент функции; конкретный смысл задаётся pattern match/guard `_byterange`.

### line 1654: `defp folder_fingerprint`

```elixir
defp folder_fingerprint(hour_path, segments) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `segments` - segment entry/list, который читается, кодируется или мержится.

### line 1658: `defp folder_fingerprint`

```elixir
defp folder_fingerprint(hour_path, segments, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `segments` - segment entry/list, который читается, кодируется или мержится.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 1662: `defp folder_fingerprint`

```elixir
defp folder_fingerprint(hour_path, segments, opts, nil) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `segments` - segment entry/list, который читается, кодируется или мержится.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.
- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.

### line 1666: `defp folder_fingerprint`

```elixir
defp folder_fingerprint(hour_path, segments, opts, file_count) when is_integer(file_count) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `segments` - segment entry/list, который читается, кодируется или мержится.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.
- `file_count` - аргумент функции; конкретный смысл задаётся pattern match/guard `file_count`.

### line 1677: `defp maybe_stat_hour_path`

```elixir
defp maybe_stat_hour_path(hour_path, opts) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 1689: `defp maybe_sampled_file_stats`

```elixir
defp maybe_sampled_file_stats(hour_path, segments, opts) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `segments` - segment entry/list, который читается, кодируется или мержится.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 1697: `defp sampled_file_stats`

```elixir
defp sampled_file_stats(hour_path, segments) when is_list(segments) do
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `segments` - segment entry/list, который читается, кодируется или мержится.

### line 1722: `defp sampled_file_stats`

```elixir
defp sampled_file_stats(_hour_path, _segments), do: []
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `hour_path` - hour path/hour key или данные HourIndex.
- `segments` - segment entry/list, который читается, кодируется или мержится.

### line 1724: `defp sample_segments`

```elixir
defp sample_segments([]), do: []
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.

### line 1726: `defp sample_segments`

```elixir
defp sample_segments(segments) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segments` - segment entry/list, который читается, кодируется или мержится.

### line 1741: `defp summary`

```elixir
defp summary([], _ranges) do
```

**Роль.** строит агрегированный summary из segments.

**Параметры.**

- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.
- `ranges` - аргумент функции; конкретный смысл задаётся pattern match/guard `_ranges`.

### line 1745: `defp summary`

```elixir
defp summary(segments, ranges) do
```

**Роль.** строит агрегированный summary из segments.

**Параметры.**

- `segments` - segment entry/list, который читается, кодируется или мержится.
- `ranges` - аргумент функции; конкретный смысл задаётся pattern match/guard `ranges`.

### line 1755: `defp summary_for_upsert`

```elixir
defp summary_for_upsert(index, segments, segments_to_upsert, ranges, :append, segment_count) when is_integer(segment_count) and segment_count >= 0 and segments_to_upsert != [] do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `segments` - segment entry/list, который читается, кодируется или мержится.
- `segments_to_upsert` - segment entry/list, который читается, кодируется или мержится.
- `ranges` - аргумент функции; конкретный смысл задаётся pattern match/guard `ranges`.
- `:append` - аргумент функции; конкретный смысл задаётся pattern match/guard `:append`.
- `segment_count` - segment entry/list, который читается, кодируется или мержится.

### line 1771: `defp summary_for_upsert`

```elixir
defp summary_for_upsert(_index, segments, _segments_to_upsert, ranges, _merge_mode, _count), do: summary(segments, ranges)
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `segments` - segment entry/list, который читается, кодируется или мержится.
- `segments_to_upsert` - segment entry/list, который читается, кодируется или мержится.
- `ranges` - аргумент функции; конкретный смысл задаётся pattern match/guard `ranges`.
- `merge_mode` - аргумент функции; конкретный смысл задаётся pattern match/guard `_merge_mode`.
- `count` - аргумент функции; конкретный смысл задаётся pattern match/guard `_count`.

### line 1774: `defp append_summary_bytes`

```elixir
defp append_summary_bytes(summary, segments, segments_to_upsert) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `summary` - summary hour/camera данных без полного списка сегментов.
- `segments` - segment entry/list, который читается, кодируется или мержится.
- `segments_to_upsert` - segment entry/list, который читается, кодируется или мержится.

### line 1781: `defp segments_bytes`

```elixir
defp segments_bytes(segments) when is_list(segments) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segments` - segment entry/list, который читается, кодируется или мержится.

### line 1790: `defp first_segment_unix_ms`

```elixir
defp first_segment_unix_ms([segment | _rest]), do: Map.fetch!(segment, :unix_ms)
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `[segment | _rest]` - segment entry/list, который читается, кодируется или мержится.

### line 1791: `defp first_segment_unix_ms`

```elixir
defp first_segment_unix_ms([]), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.

### line 1793: `defp last_segment_unix_ms`

```elixir
defp last_segment_unix_ms(segments) when is_list(segments) and segments != [] do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segments` - segment entry/list, который читается, кодируется или мержится.

### line 1797: `defp last_segment_unix_ms`

```elixir
defp last_segment_unix_ms(_segments), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segments` - segment entry/list, который читается, кодируется или мержится.

### line 1799: `defp layout_for_segments`

```elixir
defp layout_for_segments(segments) when is_list(segments) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segments` - segment entry/list, который читается, кодируется или мержится.

### line 1811: `defp layout_for_segments`

```elixir
defp layout_for_segments(_segments), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segments` - segment entry/list, который читается, кодируется или мержится.

### line 1813: `defp layout_for_upsert`

```elixir
defp layout_for_upsert(index, _segments, segments_to_upsert, :append) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `segments` - segment entry/list, который читается, кодируется или мержится.
- `segments_to_upsert` - segment entry/list, который читается, кодируется или мержится.
- `:append` - аргумент функции; конкретный смысл задаётся pattern match/guard `:append`.

### line 1817: `defp layout_for_upsert`

```elixir
defp layout_for_upsert(_index, segments, _segments_to_upsert, _merge_mode) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `segments` - segment entry/list, который читается, кодируется или мержится.
- `segments_to_upsert` - segment entry/list, который читается, кодируется или мержится.
- `merge_mode` - аргумент функции; конкретный смысл задаётся pattern match/guard `_merge_mode`.

### line 1821: `defp merge_layouts`

```elixir
defp merge_layouts(:mixed, _layout), do: :mixed
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `:mixed` - аргумент функции; конкретный смысл задаётся pattern match/guard `:mixed`.
- `layout` - аргумент функции; конкретный смысл задаётся pattern match/guard `_layout`.

### line 1822: `defp merge_layouts`

```elixir
defp merge_layouts(_layout, :mixed), do: :mixed
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `layout` - аргумент функции; конкретный смысл задаётся pattern match/guard `_layout`.
- `:mixed` - аргумент функции; конкретный смысл задаётся pattern match/guard `:mixed`.

### line 1823: `defp merge_layouts`

```elixir
defp merge_layouts(nil, layout), do: layout
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.
- `layout` - аргумент функции; конкретный смысл задаётся pattern match/guard `layout`.

### line 1824: `defp merge_layouts`

```elixir
defp merge_layouts(layout, nil), do: layout
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `layout` - аргумент функции; конкретный смысл задаётся pattern match/guard `layout`.
- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.

### line 1825: `defp merge_layouts`

```elixir
defp merge_layouts(layout, layout), do: layout
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `layout` - аргумент функции; конкретный смысл задаётся pattern match/guard `layout`.
- `layout` - аргумент функции; конкретный смысл задаётся pattern match/guard `layout`.

### line 1826: `defp merge_layouts`

```elixir
defp merge_layouts(_left, _right), do: :mixed
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `left` - аргумент функции; конкретный смысл задаётся pattern match/guard `_left`.
- `right` - аргумент функции; конкретный смысл задаётся pattern match/guard `_right`.

### line 1828: `defp decode`

```elixir
defp decode(body) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `body` - binary payload, который кодируется/декодируется.

### line 1836: `defp decode_framed`

```elixir
defp decode_framed(body) when is_binary(body) do
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `body` - binary payload, который кодируется/декодируется.

### line 1852: `defp decode_framed_payload`

```elixir
defp decode_framed_payload( <<_magic::binary-size(@framed_magic_bytes), header_bytes::unsigned-big-integer-size(32), rest::binary>> ) when byte_size(rest) >= header_bytes and header_bytes > 0 do
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `<<_magic::binary-size(@framed_magic_bytes)` - числовой размер/offset/лимит для бинарного формата или IO.
- `header_bytes` - числовой размер/offset/лимит для бинарного формата или IO.
- `rest` - аргумент функции; конкретный смысл задаётся pattern match/guard `rest::binary>>`.

### line 1869: `defp decode_framed_payload`

```elixir
defp decode_framed_payload(_body), do: :error
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `body` - binary payload, который кодируется/декодируется.

### line 1871: `defp decode_legacy_term`

```elixir
defp decode_legacy_term(body) do
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `body` - binary payload, который кодируется/декодируется.

### line 1882: `defp merge_framed_index`

```elixir
defp merge_framed_index(header_index, segment_index) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `header_index` - структура индекса или путь к index-файлу.
- `segment_index` - структура индекса или путь к index-файлу.

### line 1888: `defp validate`

```elixir
defp validate(%{camera: camera, hour_key: hour_key, segments: segments} = index) when is_binary(camera) and is_binary(hour_key) and is_list(segments) do
```

**Роль.** валидирует структуру после чтения/декодирования.

**Параметры.**

- `%{camera: camera, hour_key: hour_key, segments: segments}` - имя камеры или camera-level ключ.

### line 1897: `defp validate`

```elixir
defp validate(_index), do: :error
```

**Роль.** валидирует структуру после чтения/декодирования.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.

### line 1899: `defp validate_summary`

```elixir
defp validate_summary(%{camera: camera, hour_key: hour_key, summary: summary} = index) when is_binary(camera) and is_binary(hour_key) and is_map(summary) do
```

**Роль.** валидирует структуру после чтения/декодирования.

**Параметры.**

- `%{camera: camera, hour_key: hour_key, summary: summary}` - имя камеры или camera-level ключ.

### line 1904: `defp validate_summary`

```elixir
defp validate_summary(_index), do: :error
```

**Роль.** валидирует структуру после чтения/декодирования.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.

### line 1906: `defp generation_now`

```elixir
defp generation_now do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 1911: `defp safe_ls`

```elixir
defp safe_ls(path) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 1918: `defp drop_nil_values`

```elixir
defp drop_nil_values(map) do
```

**Роль.** удаляет данные из cache/index/state или готовит deletion.

**Параметры.**

- `map` - аргумент функции; конкретный смысл задаётся pattern match/guard `map`.
