# `SesameDvr.Storage.HourIndexHidx`

Durable `.hidx` формат HourIndex: superblock, records, append, prefix trim и метрики.

- Исходник: `lib/sesame_dvr/storage/hour_index_hidx.ex`
- Функций/клауза: 184

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Durable `.hidx` формат HourIndex: superblock, records, append, prefix trim и метрики. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и её роль в storage pipeline.

## Функции

### line 41: `def extension`

```elixir
def extension, do: @extension
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.** Нет явных параметров.

### line 43: `def stats`

```elixir
def stats do
```

**Роль.** возвращает метрики `.hidx` операций.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 62: `def reset_metrics`

```elixir
def reset_metrics do
```

**Роль.** сбрасывает ETS counters `.hidx`.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 68: `def clear_header_cache`

```elixir
def clear_header_cache do
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 73: `defp metric_time`

```elixir
defp metric_time(op, bytes, fun) when is_function(fun, 0), do: metric_time(op, bytes, [], fun)
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `op` - аргумент функции; конкретный смысл задаётся pattern match/guard `op`.
- `bytes` - числовой размер/offset/лимит для бинарного формата или IO.
- `fun` - аргумент функции; конкретный смысл задаётся pattern match/guard `fun`.

### line 76: `defp metric_time`

```elixir
defp metric_time(op, bytes, metadata, fun) when is_function(fun, 0) do
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `op` - аргумент функции; конкретный смысл задаётся pattern match/guard `op`.
- `bytes` - числовой размер/offset/лимит для бинарного формата или IO.
- `metadata` - аргумент функции; конкретный смысл задаётся pattern match/guard `metadata`.
- `fun` - аргумент функции; конкретный смысл задаётся pattern match/guard `fun`.

### line 84: `defp metric_record`

```elixir
defp metric_record(op, bytes, elapsed_us, metadata) when is_atom(op) do
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `op` - аргумент функции; конкретный смысл задаётся pattern match/guard `op`.
- `bytes` - числовой размер/offset/лимит для бинарного формата или IO.
- `elapsed_us` - аргумент функции; конкретный смысл задаётся pattern match/guard `elapsed_us`.
- `metadata` - аргумент функции; конкретный смысл задаётся pattern match/guard `metadata`.

### line 101: `defp metric_incr`

```elixir
defp metric_incr(key, amount \\ 1) do
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `key` - ключ cache/index/queue lookup.
- `amount` - аргумент функции; конкретный смысл задаётся pattern match/guard `amount \\ 1`.

### line 106: `defp metric_op_stats`

```elixir
defp metric_op_stats(table, op) do
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `table` - ETS table или имя таблицы cache/metrics.
- `op` - аргумент функции; конкретный смысл задаётся pattern match/guard `op`.

### line 122: `defp metric_record_reason`

```elixir
defp metric_record_reason(table, op, reason, bytes, elapsed_us) do
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `table` - ETS table или имя таблицы cache/metrics.
- `op` - аргумент функции; конкретный смысл задаётся pattern match/guard `op`.
- `reason` - причина ошибки/fallback/rewrite.
- `bytes` - числовой размер/offset/лимит для бинарного формата или IO.
- `elapsed_us` - аргумент функции; конкретный смысл задаётся pattern match/guard `elapsed_us`.

### line 148: `defp metric_reason_stats`

```elixir
defp metric_reason_stats(table, op) do
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `table` - ETS table или имя таблицы cache/metrics.
- `op` - аргумент функции; конкретный смысл задаётся pattern match/guard `op`.

### line 174: `defp metric_value`

```elixir
defp metric_value(table, key) do
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `table` - ETS table или имя таблицы cache/metrics.
- `key` - ключ cache/index/queue lookup.

### line 181: `defp header_cache_stats`

```elixir
defp header_cache_stats(metrics_table) do
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `metrics_table` - ETS table или имя таблицы cache/metrics.

### line 194: `defp table_memory_bytes`

```elixir
defp table_memory_bytes(table) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `table` - ETS table или имя таблицы cache/metrics.

### line 201: `defp metric_ms`

```elixir
defp metric_ms(value) when is_integer(value), do: Float.round(value / 1_000, 3)
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 202: `defp metric_ms`

```elixir
defp metric_ms(value) when is_float(value), do: Float.round(value / 1_000, 3)
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 203: `defp metric_ms`

```elixir
defp metric_ms(_value), do: 0.0
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 205: `defp safe_div`

```elixir
defp safe_div(_value, 0), do: 0
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `value` - входное значение для нормализации/валидации.
- `0` - аргумент функции; конкретный смысл задаётся pattern match/guard `0`.

### line 206: `defp safe_div`

```elixir
defp safe_div(value, count) when is_integer(count) and count > 0, do: value / count
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `value` - входное значение для нормализации/валидации.
- `count` - аргумент функции; конкретный смысл задаётся pattern match/guard `count`.

### line 208: `defp metric_put_max`

```elixir
defp metric_put_max(table, key, value) do
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `table` - ETS table или имя таблицы cache/metrics.
- `key` - ключ cache/index/queue lookup.
- `value` - входное значение для нормализации/валидации.

### line 219: `defp ensure_metrics_table`

```elixir
defp ensure_metrics_table do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 239: `defp ensure_header_cache_table`

```elixir
defp ensure_header_cache_table do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 259: `def path_for_term_path`

```elixir
def path_for_term_path(path) when is_binary(path) do
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 267: `def hidx_path?`

```elixir
def hidx_path?(path) when is_binary(path), do: String.ends_with?(path, @extension)
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 268: `def hidx_path?`

```elixir
def hidx_path?(_path), do: false
```

**Роль.** публичная функция storage-модуля, используемая другими подсистемами.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 270: `def load`

```elixir
def load(path, opts \\ []) when is_binary(path) do
```

**Роль.** читает `.hidx` файл полностью.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 279: `def load_summary`

```elixir
def load_summary(path, opts \\ []) when is_binary(path) do
```

**Роль.** читает summary `.hidx` через header/records.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 289: `defp load_summary_from_records`

```elixir
defp load_summary_from_records(path, opts) do
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 296: `defp load_header_summary`

```elixir
defp load_header_summary(path) do
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 314: `def rewrite`

```elixir
def rewrite(path, index, opts \\ []) when is_binary(path) and is_map(index) do
```

**Роль.** полностью переписывает `.hidx`.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.
- `index` - структура индекса или путь к index-файлу.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 319: `def rewrite`

```elixir
def rewrite(path, index, opts, reason) when is_binary(path) and is_map(index) do
```

**Роль.** полностью переписывает `.hidx`.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.
- `index` - структура индекса или путь к index-файлу.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.
- `reason` - причина ошибки/fallback/rewrite.

### line 342: `defp load_from_body`

```elixir
defp load_from_body(body, opts) do
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `body` - binary payload, который кодируется/декодируется.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 349: `defp load_from_headers`

```elixir
defp load_from_headers(_body, [], _opts, _skipped), do: :error
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `body` - binary payload, который кодируется/декодируется.
- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.
- `skipped` - аргумент функции; конкретный смысл задаётся pattern match/guard `_skipped`.

### line 351: `defp load_from_headers`

```elixir
defp load_from_headers(body, [header | rest], opts, skipped) do
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `body` - binary payload, который кодируется/декодируется.
- `[header | rest]` - элемент `.hidx` формата: header/record/frame.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.
- `skipped` - аргумент функции; конкретный смысл задаётся pattern match/guard `skipped`.

### line 364: `def append_segments`

```elixir
def append_segments(path, index, segments_to_append, opts \\ []) when is_binary(path) and is_map(index) and is_list(segments_to_append) do
```

**Роль.** append-only добавляет segment records.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.
- `index` - структура индекса или путь к index-файлу.
- `segments_to_append` - segment entry/list, который читается, кодируется или мержится.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 382: `def prefix_trim`

```elixir
def prefix_trim(path, index, deleted_count, opts \\ []) when is_binary(path) and is_map(index) and is_integer(deleted_count) do
```

**Роль.** патчит header для prefix trim.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.
- `index` - структура индекса или путь к index-файлу.
- `deleted_count` - аргумент функции; конкретный смысл задаётся pattern match/guard `deleted_count`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 400: `defp fallback_rewrite`

```elixir
defp fallback_rewrite(path, index, opts, reason) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.
- `index` - структура индекса или путь к index-файлу.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.
- `reason` - причина ошибки/fallback/rewrite.

### line 407: `defp append_existing`

```elixir
defp append_existing(path, index, segments_to_append, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.
- `index` - структура индекса или путь к index-файлу.
- `segments_to_append` - segment entry/list, который читается, кодируется или мержится.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 454: `defp update_prefix_trim_header`

```elixir
defp update_prefix_trim_header(path, index, deleted_count, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.
- `index` - структура индекса или путь к index-файлу.
- `deleted_count` - аргумент функции; конкретный смысл задаётся pattern match/guard `deleted_count`.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 493: `defp patch_header`

```elixir
defp patch_header(path) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 505: `defp read_patch_header`

```elixir
defp read_patch_header(path) do
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 524: `defp get_header_cache`

```elixir
defp get_header_cache(path) when is_binary(path) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 531: `defp put_header_cache`

```elixir
defp put_header_cache(path, header) when is_binary(path) and is_map(header) do
```

**Роль.** обновляет map/cache/state новым значением.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.
- `header` - элемент `.hidx` формата: header/record/frame.

### line 537: `defp invalidate_header_cache`

```elixir
defp invalidate_header_cache(path) when is_binary(path) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 543: `defp prefix_trim_deleted_through_seq`

```elixir
defp prefix_trim_deleted_through_seq(previous_header, deleted_count) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `previous_header` - элемент `.hidx` формата: header/record/frame.
- `deleted_count` - аргумент функции; конкретный смысл задаётся pattern match/guard `deleted_count`.

### line 559: `defp first_live_seq`

```elixir
defp first_live_seq(%{live_count: live_count}) when is_integer(live_count) and live_count <= 0, do: 0
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{live_count: live_count}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{live_count: live_count}`.

### line 562: `defp first_live_seq`

```elixir
defp first_live_seq(%{deleted_through_seq: deleted_through_seq}) when is_integer(deleted_through_seq) and deleted_through_seq > 0, do: deleted_through_seq + 1
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{deleted_through_seq: deleted_through_seq}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{deleted_through_seq: deleted_through_seq}`.

### line 566: `defp first_live_seq`

```elixir
defp first_live_seq(_header), do: 2
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `header` - элемент `.hidx` формата: header/record/frame.

### line 568: `defp read_header`

```elixir
defp read_header(file) do
```

**Роль.** читает данные из файла/cache и приводит к внутренней структуре.

**Параметры.**

- `file` - аргумент функции; конкретный смысл задаётся pattern match/guard `file`.

### line 576: `defp encode_file`

```elixir
defp encode_file(index) do
```

**Роль.** кодирует структуру в durable/binary представление.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.

### line 588: `defp record_count`

```elixir
defp record_count(index), do: 1 + length(Map.get(index, :segments, []))
```

**Роль.** ведёт или агрегирует метрики операции.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.

### line 590: `defp header_from_index`

```elixir
defp header_from_index(index, committed_offset, record_count, opts \\ []) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `committed_offset` - числовой размер/offset/лимит для бинарного формата или IO.
- `record_count` - элемент `.hidx` формата: header/record/frame.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 613: `defp encode_superblock`

```elixir
defp encode_superblock(header) do
```

**Роль.** кодирует структуру в durable/binary представление.

**Параметры.**

- `header` - элемент `.hidx` формата: header/record/frame.

### line 625: `defp encode_patch_superblock_writes`

```elixir
defp encode_patch_superblock_writes(header) do
```

**Роль.** кодирует структуру в durable/binary представление.

**Параметры.**

- `header` - элемент `.hidx` формата: header/record/frame.

### line 641: `defp encode_superblock_body`

```elixir
defp encode_superblock_body(header) do
```

**Роль.** кодирует структуру в durable/binary представление.

**Параметры.**

- `header` - элемент `.hidx` формата: header/record/frame.

### line 666: `defp empty_superblock`

```elixir
defp empty_superblock, do: :binary.copy(<<0>>, @superblock_size)
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.** Нет явных параметров.

### line 668: `defp decode_header`

```elixir
defp decode_header(body) when byte_size(body) >= @records_offset do
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `body` - binary payload, который кодируется/декодируется.

### line 677: `defp decode_header`

```elixir
defp decode_header(_body), do: :error
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `body` - binary payload, который кодируется/декодируется.

### line 679: `defp decode_headers`

```elixir
defp decode_headers(body) when byte_size(body) >= @records_offset do
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `body` - binary payload, который кодируется/декодируется.

### line 690: `defp decode_headers`

```elixir
defp decode_headers(_body), do: []
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `body` - binary payload, который кодируется/декодируется.

### line 692: `defp decode_superblock`

```elixir
defp decode_superblock( << @superblock_magic::binary, @version::unsigned-big-integer-size(16), slot::unsigned-big-integer-size(16), generation::unsigned-big-integer-size(64), committed_offset::unsigned-big-integer-size(64), record_count::unsigned-big-integer-size(64), live_count::unsigned-big-integer-size(64), deleted_through_seq::unsigned-big-integer-size(64), created_at_unix::signed-big-integer-size(64), updated_at_unix::signed-big-integer-size(64), from_unix_ms::signed-big-integer-size(64), to_unix_ms::signed-big-integer-size(64), latest_segment_unix_ms::signed-big-integer-size(64), bytes_total::unsigned-big-integer-size(64), flags::unsigned-big-integer-size(32), layout::unsigned-big-integer-size(16), coverage_bitmap::binary-size(@coverage_bitmap_bytes), crc::unsigned-big-integer-size(32), _padding::binary >> = superblock ) when slot in [0, 1] and committed_offset >= @records_offset do
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `<< @superblock_magic::binary` - binary payload, который кодируется/декодируется.
- `@version::unsigned-big-integer-size(16)` - числовой размер/offset/лимит для бинарного формата или IO.
- `slot` - аргумент функции; конкретный смысл задаётся pattern match/guard `slot::unsigned-big-integer-size(16)`.
- `generation` - аргумент функции; конкретный смысл задаётся pattern match/guard `generation::unsigned-big-integer-size(64)`.
- `committed_offset` - числовой размер/offset/лимит для бинарного формата или IO.
- `record_count` - элемент `.hidx` формата: header/record/frame.
- `live_count` - аргумент функции; конкретный смысл задаётся pattern match/guard `live_count::unsigned-big-integer-size(64)`.
- `deleted_through_seq` - аргумент функции; конкретный смысл задаётся pattern match/guard `deleted_through_seq::unsigned-big-integer-size(64)`.
- `created_at_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `created_at_unix::signed-big-integer-size(64)`.
- `updated_at_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `updated_at_unix::signed-big-integer-size(64)`.
- `from_unix_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `from_unix_ms::signed-big-integer-size(64)`.
- `to_unix_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `to_unix_ms::signed-big-integer-size(64)`.
- `latest_segment_unix_ms` - segment entry/list, который читается, кодируется или мержится.
- `bytes_total` - числовой размер/offset/лимит для бинарного формата или IO.
- `flags` - аргумент функции; конкретный смысл задаётся pattern match/guard `flags::unsigned-big-integer-size(32)`.
- `layout` - аргумент функции; конкретный смысл задаётся pattern match/guard `layout::unsigned-big-integer-size(16)`.
- `coverage_bitmap` - аргумент функции; конкретный смысл задаётся pattern match/guard `coverage_bitmap::binary-size(@coverage_bitmap_bytes)`.
- `crc` - аргумент функции; конкретный смысл задаётся pattern match/guard `crc::unsigned-big-integer-size(32)`.
- `padding` - аргумент функции; конкретный смысл задаётся pattern match/guard `_padding::binary >> = superblock`.

### line 742: `defp decode_superblock`

```elixir
defp decode_superblock(_superblock), do: :error
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `superblock` - аргумент функции; конкретный смысл задаётся pattern match/guard `_superblock`.

### line 744: `defp header_to_summary_index`

```elixir
defp header_to_summary_index(header, camera, hour_key) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `header` - элемент `.hidx` формата: header/record/frame.
- `camera` - имя камеры или camera-level ключ.
- `hour_key` - hour path/hour key или данные HourIndex.

### line 764: `defp header_flags`

```elixir
defp header_flags(index) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.

### line 772: `defp header_has_deleted_filenames?`

```elixir
defp header_has_deleted_filenames?(%{flags: flags}) when is_integer(flags) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{flags: flags}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{flags: flags}`.

### line 776: `defp header_has_deleted_filenames?`

```elixir
defp header_has_deleted_filenames?(_header), do: false
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `header` - элемент `.hidx` формата: header/record/frame.

### line 778: `defp encode_metadata_record`

```elixir
defp encode_metadata_record(index, seq) do
```

**Роль.** кодирует структуру в durable/binary представление.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.
- `seq` - аргумент функции; конкретный смысл задаётся pattern match/guard `seq`.

### line 792: `defp encode_segment_records`

```elixir
defp encode_segment_records(segments, start_seq) do
```

**Роль.** кодирует структуру в durable/binary представление.

**Параметры.**

- `segments` - segment entry/list, который читается, кодируется или мержится.
- `start_seq` - аргумент функции; конкретный смысл задаётся pattern match/guard `start_seq`.

### line 799: `defp encode_segment_record`

```elixir
defp encode_segment_record(segment, seq) do
```

**Роль.** кодирует структуру в durable/binary представление.

**Параметры.**

- `segment` - segment entry/list, который читается, кодируется или мержится.
- `seq` - аргумент функции; конкретный смысл задаётся pattern match/guard `seq`.

### line 823: `defp encode_frame`

```elixir
defp encode_frame(record_type, record_version, seq, payload) do
```

**Роль.** кодирует структуру в durable/binary представление.

**Параметры.**

- `record_type` - элемент `.hidx` формата: header/record/frame.
- `record_version` - элемент `.hidx` формата: header/record/frame.
- `seq` - аргумент функции; конкретный смысл задаётся pattern match/guard `seq`.
- `payload` - binary payload, который кодируется/декодируется.

### line 837: `defp decode_records`

```elixir
defp decode_records(body, committed_offset) when is_integer(committed_offset) and committed_offset >= @records_offset and byte_size(body) >= committed_offset do
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `body` - binary payload, который кодируется/декодируется.
- `committed_offset` - числовой размер/offset/лимит для бинарного формата или IO.

### line 845: `defp decode_records`

```elixir
defp decode_records(_body, _committed_offset), do: :error
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `body` - binary payload, который кодируется/декодируется.
- `committed_offset` - числовой размер/offset/лимит для бинарного формата или IO.

### line 847: `defp decode_frames`

```elixir
defp decode_frames(<<>>, acc), do: {:ok, Enum.reverse(acc)}
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `<<>>` - аргумент функции; конкретный смысл задаётся pattern match/guard `<<>>`.
- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `acc`.

### line 849: `defp decode_frames`

```elixir
defp decode_frames( << @frame_magic::binary, record_type::unsigned-big-integer-size(16), record_version::unsigned-big-integer-size(16), seq::unsigned-big-integer-size(64), payload_len::unsigned-big-integer-size(32), crc::unsigned-big-integer-size(32), rest::binary >>, acc ) when byte_size(rest) >= payload_len do
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `<< @frame_magic::binary` - binary payload, который кодируется/декодируется.
- `record_type` - элемент `.hidx` формата: header/record/frame.
- `record_version` - элемент `.hidx` формата: header/record/frame.
- `seq` - аргумент функции; конкретный смысл задаётся pattern match/guard `seq::unsigned-big-integer-size(64)`.
- `payload_len` - binary payload, который кодируется/декодируется.
- `crc` - аргумент функции; конкретный смысл задаётся pattern match/guard `crc::unsigned-big-integer-size(32)`.
- `rest` - аргумент функции; конкретный смысл задаётся pattern match/guard `rest::binary >>`.
- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `acc`.

### line 873: `defp decode_frames`

```elixir
defp decode_frames(_tail, _acc), do: :error
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `tail` - аргумент функции; конкретный смысл задаётся pattern match/guard `_tail`.
- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `_acc`.

### line 875: `defp records_to_index`

```elixir
defp records_to_index(records, header, opts) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `records` - элемент `.hidx` формата: header/record/frame.
- `header` - элемент `.hidx` формата: header/record/frame.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 937: `defp decode_record`

```elixir
defp decode_record(%{type: @metadata_record, version: @metadata_version_v1, payload: payload}), do: decode_metadata_v1(payload)
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `%{type: @metadata_record, version: @metadata_version_v1, payload: payload}` - binary payload, который кодируется/декодируется.

### line 940: `defp decode_record`

```elixir
defp decode_record(%{type: @metadata_record, version: @metadata_version_v2, payload: payload}), do: decode_metadata_v2(payload)
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `%{type: @metadata_record, version: @metadata_version_v2, payload: payload}` - binary payload, который кодируется/декодируется.

### line 943: `defp decode_record`

```elixir
defp decode_record(%{type: @metadata_record, version: @metadata_version_v3, payload: payload}), do: decode_metadata_v3(payload)
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `%{type: @metadata_record, version: @metadata_version_v3, payload: payload}` - binary payload, который кодируется/декодируется.

### line 946: `defp decode_record`

```elixir
defp decode_record(%{type: @metadata_record, version: @metadata_version, payload: payload}), do: decode_metadata_v4(payload)
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `%{type: @metadata_record, version: @metadata_version, payload: payload}` - binary payload, который кодируется/декодируется.

### line 949: `defp decode_record`

```elixir
defp decode_record(%{ type: @segment_append_record, version: @segment_version, payload: payload }), do: decode_segment_v1(payload)
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `%{ type: @segment_append_record, version: @segment_version, payload: payload }` - segment entry/list, который читается, кодируется или мержится.

### line 956: `defp decode_record`

```elixir
defp decode_record(_record), do: :skip
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `record` - элемент `.hidx` формата: header/record/frame.

### line 958: `defp decode_metadata_v1`

```elixir
defp decode_metadata_v1(<< created_at_unix::signed-big-integer-size(64), layout::unsigned-big-integer-size(16), rest::binary >>) do
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `<< created_at_unix::signed-big-integer-size(64)` - числовой размер/offset/лимит для бинарного формата или IO.
- `layout` - аргумент функции; конкретный смысл задаётся pattern match/guard `layout::unsigned-big-integer-size(16)`.
- `rest` - аргумент функции; конкретный смысл задаётся pattern match/guard `rest::binary >>`.

### line 980: `defp decode_metadata_v1`

```elixir
defp decode_metadata_v1(_payload), do: :error
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `payload` - binary payload, который кодируется/декодируется.

### line 982: `defp decode_metadata_v2`

```elixir
defp decode_metadata_v2(<< created_at_unix::signed-big-integer-size(64), layout::unsigned-big-integer-size(16), rest::binary >>) do
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `<< created_at_unix::signed-big-integer-size(64)` - числовой размер/offset/лимит для бинарного формата или IO.
- `layout` - аргумент функции; конкретный смысл задаётся pattern match/guard `layout::unsigned-big-integer-size(16)`.
- `rest` - аргумент функции; конкретный смысл задаётся pattern match/guard `rest::binary >>`.

### line 1007: `defp decode_metadata_v2`

```elixir
defp decode_metadata_v2(_payload), do: :error
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `payload` - binary payload, который кодируется/декодируется.

### line 1009: `defp decode_metadata_v3`

```elixir
defp decode_metadata_v3(<< created_at_unix::signed-big-integer-size(64), layout::unsigned-big-integer-size(16), rest::binary >>) do
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `<< created_at_unix::signed-big-integer-size(64)` - числовой размер/offset/лимит для бинарного формата или IO.
- `layout` - аргумент функции; конкретный смысл задаётся pattern match/guard `layout::unsigned-big-integer-size(16)`.
- `rest` - аргумент функции; конкретный смысл задаётся pattern match/guard `rest::binary >>`.

### line 1035: `defp decode_metadata_v3`

```elixir
defp decode_metadata_v3(_payload), do: :error
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `payload` - binary payload, который кодируется/декодируется.

### line 1037: `defp decode_metadata_v4`

```elixir
defp decode_metadata_v4(<< created_at_unix::signed-big-integer-size(64), layout::unsigned-big-integer-size(16), rest::binary >>) do
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `<< created_at_unix::signed-big-integer-size(64)` - числовой размер/offset/лимит для бинарного формата или IO.
- `layout` - аргумент функции; конкретный смысл задаётся pattern match/guard `layout::unsigned-big-integer-size(16)`.
- `rest` - аргумент функции; конкретный смысл задаётся pattern match/guard `rest::binary >>`.

### line 1062: `defp decode_metadata_v4`

```elixir
defp decode_metadata_v4(_payload), do: :error
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `payload` - binary payload, который кодируется/декодируется.

### line 1064: `defp decode_segment_v1`

```elixir
defp decode_segment_v1(<< unix_ms::signed-big-integer-size(64), unix::signed-big-integer-size(64), duration_us::signed-big-integer-size(64), size::unsigned-big-integer-size(64), layout::unsigned-big-integer-size(16), flags::unsigned-big-integer-size(32), init_offset::unsigned-big-integer-size(64), init_length::unsigned-big-integer-size(32), media_offset::unsigned-big-integer-size(64), media_length::unsigned-big-integer-size(32), base_decode_time::unsigned-big-integer-size(64), fragment_count::unsigned-big-integer-size(32), rest::binary >>) do
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `<< unix_ms::signed-big-integer-size(64)` - числовой размер/offset/лимит для бинарного формата или IO.
- `unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `unix::signed-big-integer-size(64)`.
- `duration_us` - аргумент функции; конкретный смысл задаётся pattern match/guard `duration_us::signed-big-integer-size(64)`.
- `size` - числовой размер/offset/лимит для бинарного формата или IO.
- `layout` - аргумент функции; конкретный смысл задаётся pattern match/guard `layout::unsigned-big-integer-size(16)`.
- `flags` - аргумент функции; конкретный смысл задаётся pattern match/guard `flags::unsigned-big-integer-size(32)`.
- `init_offset` - числовой размер/offset/лимит для бинарного формата или IO.
- `init_length` - аргумент функции; конкретный смысл задаётся pattern match/guard `init_length::unsigned-big-integer-size(32)`.
- `media_offset` - числовой размер/offset/лимит для бинарного формата или IO.
- `media_length` - аргумент функции; конкретный смысл задаётся pattern match/guard `media_length::unsigned-big-integer-size(32)`.
- `base_decode_time` - аргумент функции; конкретный смысл задаётся pattern match/guard `base_decode_time::unsigned-big-integer-size(64)`.
- `fragment_count` - аргумент функции; конкретный смысл задаётся pattern match/guard `fragment_count::unsigned-big-integer-size(32)`.
- `rest` - аргумент функции; конкретный смысл задаётся pattern match/guard `rest::binary >>`.

### line 1114: `defp decode_segment_v1`

```elixir
defp decode_segment_v1(_payload), do: :error
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `payload` - binary payload, который кодируется/декодируется.

### line 1116: `defp maybe_put_duration`

```elixir
defp maybe_put_duration(segment, flags, duration_us) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `segment` - segment entry/list, который читается, кодируется или мержится.
- `flags` - аргумент функции; конкретный смысл задаётся pattern match/guard `flags`.
- `duration_us` - аргумент функции; конкретный смысл задаётся pattern match/guard `duration_us`.

### line 1131: `defp maybe_put_byterange`

```elixir
defp maybe_put_byterange(segment, flags, key, flag, offset, length) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `segment` - segment entry/list, который читается, кодируется или мержится.
- `flags` - аргумент функции; конкретный смысл задаётся pattern match/guard `flags`.
- `key` - ключ cache/index/queue lookup.
- `flag` - аргумент функции; конкретный смысл задаётся pattern match/guard `flag`.
- `offset` - числовой размер/offset/лимит для бинарного формата или IO.
- `length` - аргумент функции; конкретный смысл задаётся pattern match/guard `length`.

### line 1139: `defp maybe_put_base_decode_time`

```elixir
defp maybe_put_base_decode_time(segment, flags, base_decode_time) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `segment` - segment entry/list, который читается, кодируется или мержится.
- `flags` - аргумент функции; конкретный смысл задаётся pattern match/guard `flags`.
- `base_decode_time` - аргумент функции; конкретный смысл задаётся pattern match/guard `base_decode_time`.

### line 1147: `defp maybe_put_init_signature`

```elixir
defp maybe_put_init_signature(segment, flags, init_signature) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `segment` - segment entry/list, который читается, кодируется или мержится.
- `flags` - аргумент функции; конкретный смысл задаётся pattern match/guard `flags`.
- `init_signature` - аргумент функции; конкретный смысл задаётся pattern match/guard `init_signature`.

### line 1155: `defp maybe_put_fragment_count`

```elixir
defp maybe_put_fragment_count(segment, flags, fragment_count) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `segment` - segment entry/list, который читается, кодируется или мержится.
- `flags` - аргумент функции; конкретный смысл задаётся pattern match/guard `flags`.
- `fragment_count` - аргумент функции; конкретный смысл задаётся pattern match/guard `fragment_count`.

### line 1163: `defp encode_fingerprint`

```elixir
defp encode_fingerprint(%{mtime: mtime, size: size, file_count: file_count}) do
```

**Роль.** кодирует структуру в durable/binary представление.

**Параметры.**

- `%{mtime: mtime, size: size, file_count: file_count}` - числовой размер/offset/лимит для бинарного формата или IO.

### line 1172: `defp encode_fingerprint`

```elixir
defp encode_fingerprint(_fingerprint), do: <<0::unsigned-big-integer-size(8)>>
```

**Роль.** кодирует структуру в durable/binary представление.

**Параметры.**

- `fingerprint` - аргумент функции; конкретный смысл задаётся pattern match/guard `_fingerprint`.

### line 1174: `defp encode_deleted_filenames`

```elixir
defp encode_deleted_filenames(value) do
```

**Роль.** кодирует структуру в durable/binary представление.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1188: `defp decode_fingerprint`

```elixir
defp decode_fingerprint(<<0::unsigned-big-integer-size(8), rest::binary>>), do: {:ok, nil, rest}
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `<<0::unsigned-big-integer-size(8)` - числовой размер/offset/лимит для бинарного формата или IO.
- `rest` - аргумент функции; конкретный смысл задаётся pattern match/guard `rest::binary>>`.

### line 1191: `defp decode_fingerprint`

```elixir
defp decode_fingerprint(<< 1::unsigned-big-integer-size(8), year::unsigned-big-integer-size(16), month::unsigned-big-integer-size(8), day::unsigned-big-integer-size(8), hour::unsigned-big-integer-size(8), minute::unsigned-big-integer-size(8), second::unsigned-big-integer-size(8), size::signed-big-integer-size(64), file_count::unsigned-big-integer-size(64), rest::binary >>) do
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `<< 1::unsigned-big-integer-size(8)` - числовой размер/offset/лимит для бинарного формата или IO.
- `year` - аргумент функции; конкретный смысл задаётся pattern match/guard `year::unsigned-big-integer-size(16)`.
- `month` - аргумент функции; конкретный смысл задаётся pattern match/guard `month::unsigned-big-integer-size(8)`.
- `day` - аргумент функции; конкретный смысл задаётся pattern match/guard `day::unsigned-big-integer-size(8)`.
- `hour` - hour path/hour key или данные HourIndex.
- `minute` - аргумент функции; конкретный смысл задаётся pattern match/guard `minute::unsigned-big-integer-size(8)`.
- `second` - аргумент функции; конкретный смысл задаётся pattern match/guard `second::unsigned-big-integer-size(8)`.
- `size` - числовой размер/offset/лимит для бинарного формата или IO.
- `file_count` - аргумент функции; конкретный смысл задаётся pattern match/guard `file_count::unsigned-big-integer-size(64)`.
- `rest` - аргумент функции; конкретный смысл задаётся pattern match/guard `rest::binary >>`.

### line 1213: `defp decode_fingerprint`

```elixir
defp decode_fingerprint(_payload), do: :error
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `payload` - binary payload, который кодируется/декодируется.

### line 1215: `defp decode_deleted_filenames`

```elixir
defp decode_deleted_filenames(<<count::unsigned-big-integer-size(32), rest::binary>>) do
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `<<count::unsigned-big-integer-size(32)` - числовой размер/offset/лимит для бинарного формата или IO.
- `rest` - аргумент функции; конкретный смысл задаётся pattern match/guard `rest::binary>>`.

### line 1219: `defp decode_deleted_filenames`

```elixir
defp decode_deleted_filenames(_payload), do: :error
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `payload` - binary payload, который кодируется/декодируется.

### line 1221: `defp decode_deleted_filenames`

```elixir
defp decode_deleted_filenames(rest, 0, acc), do: {:ok, Enum.reverse(acc), rest}
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `rest` - аргумент функции; конкретный смысл задаётся pattern match/guard `rest`.
- `0` - аргумент функции; конкретный смысл задаётся pattern match/guard `0`.
- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `acc`.

### line 1223: `defp decode_deleted_filenames`

```elixir
defp decode_deleted_filenames(rest, count, acc) when count > 0 do
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `rest` - аргумент функции; конкретный смысл задаётся pattern match/guard `rest`.
- `count` - аргумент функции; конкретный смысл задаётся pattern match/guard `count`.
- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `acc`.

### line 1233: `defp decode_event_ranges`

```elixir
defp decode_event_ranges(<<size::unsigned-big-integer-size(32), rest::binary>>) when byte_size(rest) >= size do
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `<<size::unsigned-big-integer-size(32)` - числовой размер/offset/лимит для бинарного формата или IO.
- `rest` - аргумент функции; конкретный смысл задаётся pattern match/guard `rest::binary>>`.

### line 1245: `defp decode_event_ranges`

```elixir
defp decode_event_ranges(_payload), do: :error
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `payload` - binary payload, который кодируется/декодируется.

### line 1247: `defp normalize_event_ranges`

```elixir
defp normalize_event_ranges(ranges) when is_list(ranges) do
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `ranges` - аргумент функции; конкретный смысл задаётся pattern match/guard `ranges`.

### line 1262: `defp normalize_event_ranges`

```elixir
defp normalize_event_ranges(_ranges), do: []
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `ranges` - аргумент функции; конкретный смысл задаётся pattern match/guard `_ranges`.

### line 1264: `defp normalize_deleted_filenames`

```elixir
defp normalize_deleted_filenames(%MapSet{} = filenames), do: MapSet.to_list(filenames)
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `%MapSet{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%MapSet{} = filenames`.

### line 1266: `defp normalize_deleted_filenames`

```elixir
defp normalize_deleted_filenames(filenames) when is_list(filenames) do
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `filenames` - аргумент функции; конкретный смысл задаётся pattern match/guard `filenames`.

### line 1270: `defp normalize_deleted_filenames`

```elixir
defp normalize_deleted_filenames(_value), do: []
```

**Роль.** нормализует входное значение к ожидаемому типу/диапазону.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1272: `defp maybe_put_deleted_filenames`

```elixir
defp maybe_put_deleted_filenames(metadata, []), do: metadata
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `metadata` - аргумент функции; конкретный смысл задаётся pattern match/guard `metadata`.
- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.

### line 1274: `defp maybe_put_deleted_filenames`

```elixir
defp maybe_put_deleted_filenames(metadata, filenames) when is_list(filenames) do
```

**Роль.** условно выполняет шаг в зависимости от данных, opts или runtime state.

**Параметры.**

- `metadata` - аргумент функции; конкретный смысл задаётся pattern match/guard `metadata`.
- `filenames` - аргумент функции; конкретный смысл задаётся pattern match/guard `filenames`.

### line 1278: `defp encode_mtime`

```elixir
defp encode_mtime({{year, month, day}, {hour, minute, second}}) do
```

**Роль.** кодирует структуру в durable/binary представление.

**Параметры.**

- `{{year, month, day}, {hour, minute, second}}` - hour path/hour key или данные HourIndex.

### line 1289: `defp encode_mtime`

```elixir
defp encode_mtime(_mtime), do: <<0::unsigned-big-integer-size(16), 0, 0, 0, 0, 0>>
```

**Роль.** кодирует структуру в durable/binary представление.

**Параметры.**

- `mtime` - аргумент функции; конкретный смысл задаётся pattern match/guard `_mtime`.

### line 1291: `defp folder_fingerprint_from_header`

```elixir
defp folder_fingerprint_from_header(header) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `header` - элемент `.hidx` формата: header/record/frame.

### line 1295: `defp coverage_bitmap_from_index`

```elixir
defp coverage_bitmap_from_index(index) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `index` - структура индекса или путь к index-файлу.

### line 1312: `defp coverage_bitmap_from_ranges`

```elixir
defp coverage_bitmap_from_ranges(hour_key, ranges) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_key` - hour path/hour key или данные HourIndex.
- `ranges` - аргумент функции; конкретный смысл задаётся pattern match/guard `ranges`.

### line 1322: `defp coverage_bitmap_from_segments`

```elixir
defp coverage_bitmap_from_segments(hour_key, segments) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_key` - hour path/hour key или данные HourIndex.
- `segments` - segment entry/list, который читается, кодируется или мержится.

### line 1332: `defp coverage_bitmap_from_second_bounds`

```elixir
defp coverage_bitmap_from_second_bounds(bounds) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `bounds` - аргумент функции; конкретный смысл задаётся pattern match/guard `bounds`.

### line 1348: `defp set_coverage_bit`

```elixir
defp set_coverage_bit(second, bits) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `second` - аргумент функции; конкретный смысл задаётся pattern match/guard `second`.
- `bits` - аргумент функции; конкретный смысл задаётся pattern match/guard `bits`.

### line 1352: `defp range_second_bounds`

```elixir
defp range_second_bounds(%{from: from, duration: duration}, hour_start_unix) when is_number(from) and is_number(duration) and duration > 0 do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{from: from, duration: duration}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{from: from, duration: duration}`.
- `hour_start_unix` - hour path/hour key или данные HourIndex.

### line 1359: `defp range_second_bounds`

```elixir
defp range_second_bounds(_range, _hour_start_unix), do: []
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `range` - аргумент функции; конкретный смысл задаётся pattern match/guard `_range`.
- `hour_start_unix` - hour path/hour key или данные HourIndex.

### line 1361: `defp segment_second_bounds`

```elixir
defp segment_second_bounds(segment, hour_start_unix) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segment` - segment entry/list, который читается, кодируется или мержится.
- `hour_start_unix` - hour path/hour key или данные HourIndex.

### line 1374: `defp ranges_from_coverage_bitmap`

```elixir
defp ranges_from_coverage_bitmap(hour_key, bitmap) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_key` - hour path/hour key или данные HourIndex.
- `bitmap` - аргумент функции; конкретный смысл задаётся pattern match/guard `bitmap`.

### line 1383: `defp ranges_from_coverage_bits`

```elixir
defp ranges_from_coverage_bits(bits, hour_start_unix) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `bits` - аргумент функции; конкретный смысл задаётся pattern match/guard `bits`.
- `hour_start_unix` - hour path/hour key или данные HourIndex.

### line 1399: `defp coverage_bit_set?`

```elixir
defp coverage_bit_set?(bits, second) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `bits` - аргумент функции; конкретный смысл задаётся pattern match/guard `bits`.
- `second` - аргумент функции; конкретный смысл задаётся pattern match/guard `second`.

### line 1403: `defp close_coverage_range`

```elixir
defp close_coverage_range(ranges, nil, _end_second, _hour_start_unix), do: {ranges, nil}
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `ranges` - аргумент функции; конкретный смысл задаётся pattern match/guard `ranges`.
- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.
- `end_second` - аргумент функции; конкретный смысл задаётся pattern match/guard `_end_second`.
- `hour_start_unix` - hour path/hour key или данные HourIndex.

### line 1405: `defp close_coverage_range`

```elixir
defp close_coverage_range(ranges, start_second, end_second, hour_start_unix) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `ranges` - аргумент функции; конкретный смысл задаётся pattern match/guard `ranges`.
- `start_second` - аргумент функции; конкретный смысл задаётся pattern match/guard `start_second`.
- `end_second` - аргумент функции; конкретный смысл задаётся pattern match/guard `end_second`.
- `hour_start_unix` - hour path/hour key или данные HourIndex.

### line 1410: `defp camera_hour_from_path`

```elixir
defp camera_hour_from_path(path) do
```

**Роль.** строит filesystem path для storage объекта.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.

### line 1429: `defp hour_start_unix`

```elixir
defp hour_start_unix(hour_key) when is_binary(hour_key) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_key` - hour path/hour key или данные HourIndex.

### line 1443: `defp hour_start_unix`

```elixir
defp hour_start_unix(_hour_key), do: :error
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_key` - hour path/hour key или данные HourIndex.

### line 1445: `defp parse_int`

```elixir
defp parse_int(value) do
```

**Роль.** парсит/декодирует входной binary/string формат.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1452: `defp empty_coverage_bitmap`

```elixir
defp empty_coverage_bitmap, do: :binary.copy(<<0>>, @coverage_bitmap_bytes)
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.** Нет явных параметров.

### line 1454: `defp floor_number`

```elixir
defp floor_number(value) when is_integer(value), do: value
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1455: `defp floor_number`

```elixir
defp floor_number(value) when is_float(value), do: floor(value)
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1457: `defp ceil_number`

```elixir
defp ceil_number(value) when is_integer(value), do: value
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1458: `defp ceil_number`

```elixir
defp ceil_number(value) when is_float(value), do: ceil(value)
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1460: `defp ranges_for_segments`

```elixir
defp ranges_for_segments(_hour_key, [], _segment_duration), do: []
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_key` - hour path/hour key или данные HourIndex.
- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.
- `segment_duration` - segment entry/list, который читается, кодируется или мержится.

### line 1462: `defp ranges_for_segments`

```elixir
defp ranges_for_segments(hour_key, segments, segment_duration) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_key` - hour path/hour key или данные HourIndex.
- `segments` - segment entry/list, который читается, кодируется или мержится.
- `segment_duration` - segment entry/list, который читается, кодируется или мержится.

### line 1472: `defp segment_to_entry`

```elixir
defp segment_to_entry(hour_key, segment) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `hour_key` - hour path/hour key или данные HourIndex.
- `segment` - segment entry/list, который читается, кодируется или мержится.

### line 1489: `defp layout_for_segments`

```elixir
defp layout_for_segments(segments) when is_list(segments) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segments` - segment entry/list, который читается, кодируется или мержится.

### line 1501: `defp segments_bytes`

```elixir
defp segments_bytes(segments) when is_list(segments) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segments` - segment entry/list, который читается, кодируется или мержится.

### line 1510: `defp first_segment_unix_ms`

```elixir
defp first_segment_unix_ms([segment | _rest]), do: Map.get(segment, :unix_ms)
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `[segment | _rest]` - segment entry/list, который читается, кодируется или мержится.

### line 1511: `defp first_segment_unix_ms`

```elixir
defp first_segment_unix_ms([]), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.

### line 1513: `defp last_segment_unix_ms`

```elixir
defp last_segment_unix_ms(segments) when is_list(segments) and segments != [] do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segments` - segment entry/list, который читается, кодируется или мержится.

### line 1517: `defp last_segment_unix_ms`

```elixir
defp last_segment_unix_ms(_segments), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segments` - segment entry/list, который читается, кодируется или мержится.

### line 1519: `defp sized_binary`

```elixir
defp sized_binary(value) when is_binary(value) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1523: `defp sized_binary`

```elixir
defp sized_binary(_value), do: <<0::unsigned-big-integer-size(16)>>
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1525: `defp take_sized_binary`

```elixir
defp take_sized_binary(<<size::unsigned-big-integer-size(16), rest::binary>>) when byte_size(rest) >= size do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `<<size::unsigned-big-integer-size(16)` - числовой размер/offset/лимит для бинарного формата или IO.
- `rest` - аргумент функции; конкретный смысл задаётся pattern match/guard `rest::binary>>`.

### line 1531: `defp take_sized_binary`

```elixir
defp take_sized_binary(_payload), do: :error
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `payload` - binary payload, который кодируется/декодируется.

### line 1533: `defp segment_flags`

```elixir
defp segment_flags(segment) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segment` - segment entry/list, который читается, кодируется или мержится.

### line 1544: `defp put_flag`

```elixir
defp put_flag(flags, true, flag), do: flags ||| flag
```

**Роль.** обновляет map/cache/state новым значением.

**Параметры.**

- `flags` - аргумент функции; конкретный смысл задаётся pattern match/guard `flags`.
- `true` - аргумент функции; конкретный смысл задаётся pattern match/guard `true`.
- `flag` - аргумент функции; конкретный смысл задаётся pattern match/guard `flag`.

### line 1545: `defp put_flag`

```elixir
defp put_flag(flags, false, _flag), do: flags
```

**Роль.** обновляет map/cache/state новым значением.

**Параметры.**

- `flags` - аргумент функции; конкретный смысл задаётся pattern match/guard `flags`.
- `false` - аргумент функции; конкретный смысл задаётся pattern match/guard `false`.
- `flag` - аргумент функции; конкретный смысл задаётся pattern match/guard `_flag`.

### line 1547: `defp duration_us`

```elixir
defp duration_us(segment) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `segment` - segment entry/list, который читается, кодируется или мержится.

### line 1554: `defp byterange_offset`

```elixir
defp byterange_offset(%{offset: offset}) when is_integer(offset) and offset >= 0, do: offset
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{offset: offset}` - числовой размер/offset/лимит для бинарного формата или IO.

### line 1555: `defp byterange_offset`

```elixir
defp byterange_offset(%{"offset" => offset}) when is_integer(offset) and offset >= 0, do: offset
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{"offset"` - числовой размер/offset/лимит для бинарного формата или IO.

### line 1556: `defp byterange_offset`

```elixir
defp byterange_offset(_byterange), do: 0
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `byterange` - аргумент функции; конкретный смысл задаётся pattern match/guard `_byterange`.

### line 1558: `defp byterange_length`

```elixir
defp byterange_length(%{length: length}) when is_integer(length) and length >= 0, do: length
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{length: length}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{length: length}`.

### line 1559: `defp byterange_length`

```elixir
defp byterange_length(%{"length" => length}) when is_integer(length) and length >= 0, do: length
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `%{"length"` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{"length" => length}`.

### line 1560: `defp byterange_length`

```elixir
defp byterange_length(_byterange), do: 0
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `byterange` - аргумент функции; конкретный смысл задаётся pattern match/guard `_byterange`.

### line 1562: `defp layout_code`

```elixir
defp layout_code(:archive_fmp4), do: 1
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `:archive_fmp4` - аргумент функции; конкретный смысл задаётся pattern match/guard `:archive_fmp4`.

### line 1563: `defp layout_code`

```elixir
defp layout_code(:mixed), do: 65_535
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `:mixed` - аргумент функции; конкретный смысл задаётся pattern match/guard `:mixed`.

### line 1564: `defp layout_code`

```elixir
defp layout_code(_layout), do: 0
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `layout` - аргумент функции; конкретный смысл задаётся pattern match/guard `_layout`.

### line 1566: `defp layout_atom`

```elixir
defp layout_atom(1), do: :archive_fmp4
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `1` - аргумент функции; конкретный смысл задаётся pattern match/guard `1`.

### line 1567: `defp layout_atom`

```elixir
defp layout_atom(65_535), do: :mixed
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `65_535` - аргумент функции; конкретный смысл задаётся pattern match/guard `65_535`.

### line 1568: `defp layout_atom`

```elixir
defp layout_atom(_code), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `code` - аргумент функции; конкретный смысл задаётся pattern match/guard `_code`.

### line 1570: `defp integer_value`

```elixir
defp integer_value(value, _default) when is_integer(value) and value >= 0, do: value
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `value` - входное значение для нормализации/валидации.
- `default` - аргумент функции; конкретный смысл задаётся pattern match/guard `_default`.

### line 1571: `defp integer_value`

```elixir
defp integer_value(_value, default), do: default
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `value` - входное значение для нормализации/валидации.
- `default` - аргумент функции; конкретный смысл задаётся pattern match/guard `default`.

### line 1573: `defp optional_i64`

```elixir
defp optional_i64(value) when is_integer(value), do: value
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1574: `defp optional_i64`

```elixir
defp optional_i64(_value), do: @nil_i64
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1576: `defp nullable_i64`

```elixir
defp nullable_i64(@nil_i64), do: nil
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `@nil_i64` - аргумент функции; конкретный смысл задаётся pattern match/guard `@nil_i64`.

### line 1577: `defp nullable_i64`

```elixir
defp nullable_i64(value), do: value
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1579: `defp write_tmp_index`

```elixir
defp write_tmp_index(path, tmp_path, payload, opts) do
```

**Роль.** пишет durable данные на диск, обычно через tmp/rename или RawFileIO.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.
- `tmp_path` - filesystem path/root, используемый для чтения или записи storage data.
- `payload` - binary payload, который кодируется/декодируется.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 1589: `defp write_tmp_index_assuming_dir`

```elixir
defp write_tmp_index_assuming_dir(path, tmp_path, payload, opts) do
```

**Роль.** пишет durable данные на диск, обычно через tmp/rename или RawFileIO.

**Параметры.**

- `path` - filesystem path/root, используемый для чтения или записи storage data.
- `tmp_path` - filesystem path/root, используемый для чтения или записи storage data.
- `payload` - binary payload, который кодируется/декодируется.
- `opts` - keyword/options map с runtime flags, writer id, cache/IO настройками.

### line 1604: `defp next_slot`

```elixir
defp next_slot(0), do: 1
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `0` - аргумент функции; конкретный смысл задаётся pattern match/guard `0`.

### line 1605: `defp next_slot`

```elixir
defp next_slot(_slot), do: 0
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `slot` - аргумент функции; конкретный смысл задаётся pattern match/guard `_slot`.

### line 1607: `defp superblock_offset`

```elixir
defp superblock_offset(0), do: @superblock_a_offset
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `0` - аргумент функции; конкретный смысл задаётся pattern match/guard `0`.

### line 1608: `defp superblock_offset`

```elixir
defp superblock_offset(_slot), do: @superblock_b_offset
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `slot` - аргумент функции; конкретный смысл задаётся pattern match/guard `_slot`.

### line 1610: `defp pwrite_bytes`

```elixir
defp pwrite_bytes(writes) when is_list(writes) do
```

**Роль.** внутренний helper storage-модуля для частного шага обработки.

**Параметры.**

- `writes` - аргумент функции; конкретный смысл задаётся pattern match/guard `writes`.

### line 1617: `defp drop_nil_values`

```elixir
defp drop_nil_values(map) do
```

**Роль.** удаляет данные из cache/index/state или готовит deletion.

**Параметры.**

- `map` - аргумент функции; конкретный смысл задаётся pattern match/guard `map`.
