# `SesameDvr.Storage.CameraIndexCidx`

Durable fixed-slot `.cidx` формат CameraIndex с header/table/block layout и patch-hour операциями.

- Исходник: `lib/sesame_dvr/storage/camera_index_cidx.ex`
- Функций/клауза: 156

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Durable fixed-slot `.cidx` формат CameraIndex с header/table/block layout и patch-hour операциями. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в каскаде индексов.

## Функции

### line 41: `def extension`

```elixir
def extension, do: @extension
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.** Нет явных параметров.

### line 43: `def path_for_term_path`

```elixir
def path_for_term_path(path) when is_binary(path) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.

### line 51: `def term_path_for_cidx_path`

```elixir
def term_path_for_cidx_path(path) when is_binary(path) do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.

### line 59: `def stats`

```elixir
def stats do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 80: `def reset_metrics`

```elixir
def reset_metrics do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 85: `def clear_layout_cache`

```elixir
def clear_layout_cache do
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 89: `def rewrite`

```elixir
def rewrite(path, index, opts \\ []) when is_binary(path) and is_map(index) do
```

**Роль.** полностью переписывает `.cidx` файл.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `index` - index map/path или durable index representation.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 126: `def patch_hours`

```elixir
def patch_hours(path, index, changed_hour_keys, opts \\ []) when is_binary(path) and is_map(index) do
```

**Роль.** патчит changed hour slots в `.cidx`.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `index` - index map/path или durable index representation.
- `changed_hour_keys` - hour key/path/update/placement для CameraIndex.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 188: `def patch_hour_changes`

```elixir
def patch_hour_changes( path, volume_id, camera, writer_id, deleted_hour_keys, updates, opts \\ [] ) when is_binary(path) and is_binary(volume_id) and is_binary(camera) do
```

**Роль.** применяет delete/upsert changes через fixed slots.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `writer_id`.
- `deleted_hour_keys` - hour key/path/update/placement для CameraIndex.
- `updates` - пачка upsert/delete изменений.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 271: `def load`

```elixir
def load(path, volume_id, camera, writer_id, opts \\ []) when is_binary(path) and is_binary(camera) do
```

**Роль.** читает полный `.cidx`.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `writer_id`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 287: `def summary`

```elixir
def summary(path, _volume_id, camera, _writer_id, _opts \\ []) when is_binary(path) and is_binary(camera) do
```

**Роль.** читает только camera summary из header.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `_writer_id`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 302: `def hours`

```elixir
def hours(path, _volume_id, camera, writer_id, hour_keys, _opts \\ []) when is_binary(path) and is_binary(camera) do
```

**Роль.** читает выбранные hour blocks.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `writer_id`.
- `hour_keys` - hour key/path/update/placement для CameraIndex.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 330: `defp read_header_slots`

```elixir
defp read_header_slots(path) do
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `path` - filesystem path/root для index или media files.

### line 342: `defp present_entries_for_hour_keys`

```elixir
defp present_entries_for_hour_keys(table_entries, hour_keys) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table_entries` - часть `.cidx` layout: header/table/slot/block.
- `hour_keys` - hour key/path/update/placement для CameraIndex.

### line 352: `defp read_present_entry_blocks`

```elixir
defp read_present_entry_blocks(_path, [], _camera, _writer_id), do: {:ok, %{}}
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `[]` - аргумент функции; конкретный смысл задаётся pattern match/guard `[]`.
- `camera` - имя камеры, camera summary или camera-level delta.
- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `_writer_id`.

### line 354: `defp read_present_entry_blocks`

```elixir
defp read_present_entry_blocks(path, entries, camera, writer_id) do
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `entries`.
- `camera` - имя камеры, camera summary или camera-level delta.
- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `writer_id`.

### line 376: `defp read_present_entry_block`

```elixir
defp read_present_entry_block(file, entry, camera, writer_id) do
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `file` - аргумент функции; конкретный смысл задаётся pattern match/guard `file`.
- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.
- `camera` - имя камеры, camera summary или camera-level delta.
- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `writer_id`.

### line 389: `defp summary_from_header`

```elixir
defp summary_from_header(header, camera) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `header` - часть `.cidx` layout: header/table/slot/block.
- `camera` - имя камеры, camera summary или camera-level delta.

### line 405: `defp encode_file`

```elixir
defp encode_file(index, opts) do
```

**Роль.** кодирует данные в durable binary/term представление.

**Параметры.**

- `index` - index map/path или durable index representation.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 436: `defp assign_slots`

```elixir
defp assign_slots(entries, capacity) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `entries`.
- `capacity` - аргумент функции; конкретный смысл задаётся pattern match/guard `capacity`.

### line 458: `defp decode_index`

```elixir
defp decode_index(body, header, volume_id, camera, writer_id, _opts) do
```

**Роль.** декодирует durable binary/term представление.

**Параметры.**

- `body` - binary payload/bytes/CRC для durable формата или IO.
- `header` - часть `.cidx` layout: header/table/slot/block.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `writer_id`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 524: `defp prepare_patch`

```elixir
defp prepare_patch(path, index, changed_hour_keys, opts) do
```

**Роль.** готовит pwrite operations для patch.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `index` - index map/path или durable index representation.
- `changed_hour_keys` - hour key/path/update/placement для CameraIndex.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 558: `defp prepare_hour_change_patch`

```elixir
defp prepare_hour_change_patch( path, volume_id, camera, writer_id, deleted_hour_keys, updates, opts ) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `writer_id`.
- `deleted_hour_keys` - hour key/path/update/placement для CameraIndex.
- `updates` - пачка upsert/delete изменений.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 622: `defp patch_layout`

```elixir
defp patch_layout(path) do
```

**Роль.** читает layout для patch из cache/disk.

**Параметры.**

- `path` - filesystem path/root для index или media files.

### line 634: `defp read_patch_layout`

```elixir
defp read_patch_layout(path) do
```

**Роль.** читает данные из файла/cache и валидирует результат.

**Параметры.**

- `path` - filesystem path/root для index или media files.

### line 656: `defp patch_table_entries_from_changes`

```elixir
defp patch_table_entries_from_changes(layout, deleted_hour_keys, updates) do
```

**Роль.** готовит или применяет patch existing durable index.

**Параметры.**

- `layout` - часть `.cidx` layout: header/table/slot/block.
- `deleted_hour_keys` - hour key/path/update/placement для CameraIndex.
- `updates` - пачка upsert/delete изменений.

### line 736: `defp patch_table_entries`

```elixir
defp patch_table_entries(layout, index, changed_hour_keys) do
```

**Роль.** готовит или применяет patch existing durable index.

**Параметры.**

- `layout` - часть `.cidx` layout: header/table/slot/block.
- `index` - index map/path или durable index representation.
- `changed_hour_keys` - hour key/path/update/placement для CameraIndex.

### line 800: `defp table_entries_from_by_slot`

```elixir
defp table_entries_from_by_slot(by_slot, capacity) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `by_slot` - часть `.cidx` layout: header/table/slot/block.
- `capacity` - аргумент функции; конкретный смысл задаётся pattern match/guard `capacity`.

### line 805: `defp put_slot_entry`

```elixir
defp put_slot_entry(by_slot, slot, entry), do: Map.put(by_slot, slot, entry)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `by_slot` - часть `.cidx` layout: header/table/slot/block.
- `slot` - часть `.cidx` layout: header/table/slot/block.
- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.

### line 807: `defp put_epoch_entry`

```elixir
defp put_epoch_entry(by_epoch, %{state: state, epoch_hour: epoch_hour} = entry) when state in [@state_present, @state_deleted] and is_integer(epoch_hour) and epoch_hour >= 0 do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `by_epoch` - аргумент функции; конкретный смысл задаётся pattern match/guard `by_epoch`.
- `%{state: state, epoch_hour: epoch_hour}` - hour key/path/update/placement для CameraIndex.

### line 813: `defp put_epoch_entry`

```elixir
defp put_epoch_entry(by_epoch, _entry), do: by_epoch
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `by_epoch` - аргумент функции; конкретный смысл задаётся pattern match/guard `by_epoch`.
- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `_entry`.

### line 815: `defp delete_epoch_entry`

```elixir
defp delete_epoch_entry(by_epoch, %{epoch_hour: epoch_hour}) when is_integer(epoch_hour) and epoch_hour >= 0 do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `by_epoch` - аргумент функции; конкретный смысл задаётся pattern match/guard `by_epoch`.
- `%{epoch_hour: epoch_hour}` - hour key/path/update/placement для CameraIndex.

### line 820: `defp delete_epoch_entry`

```elixir
defp delete_epoch_entry(by_epoch, _entry), do: by_epoch
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `by_epoch` - аргумент функции; конкретный смысл задаётся pattern match/guard `by_epoch`.
- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `_entry`.

### line 822: `defp reusable_slot`

```elixir
defp reusable_slot(%{empty_slots: empty_slots, deleted_slots: deleted_slots}, by_slot) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{empty_slots: empty_slots, deleted_slots: deleted_slots}` - часть `.cidx` layout: header/table/slot/block.
- `by_slot` - часть `.cidx` layout: header/table/slot/block.

### line 828: `defp reusable_slot`

```elixir
defp reusable_slot(_layout, by_slot), do: reusable_slot_from_by_slot(by_slot)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `layout` - часть `.cidx` layout: header/table/slot/block.
- `by_slot` - часть `.cidx` layout: header/table/slot/block.

### line 830: `defp reusable_slot_state?`

```elixir
defp reusable_slot_state?(by_slot, slot, state) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `by_slot` - часть `.cidx` layout: header/table/slot/block.
- `slot` - часть `.cidx` layout: header/table/slot/block.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 834: `defp reusable_slot_from_by_slot`

```elixir
defp reusable_slot_from_by_slot(by_slot) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `by_slot` - часть `.cidx` layout: header/table/slot/block.

### line 847: `defp normalize_hour_key_list`

```elixir
defp normalize_hour_key_list(%MapSet{} = changed_hour_keys), do: MapSet.to_list(changed_hour_keys)
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `%MapSet{}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%MapSet{} = changed_hour_keys`.

### line 850: `defp normalize_hour_key_list`

```elixir
defp normalize_hour_key_list(changed_hour_keys) when is_list(changed_hour_keys), do: changed_hour_keys
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `changed_hour_keys` - hour key/path/update/placement для CameraIndex.

### line 853: `defp normalize_hour_key_list`

```elixir
defp normalize_hour_key_list(changed_hour_key), do: List.wrap(changed_hour_key)
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `changed_hour_key` - hour key/path/update/placement для CameraIndex.

### line 855: `defp normalize_patch_updates`

```elixir
defp normalize_patch_updates(updates) do
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `updates` - пачка upsert/delete изменений.

### line 868: `defp header_from_index`

```elixir
defp header_from_index(index, table_entries, capacity, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index` - index map/path или durable index representation.
- `table_entries` - часть `.cidx` layout: header/table/slot/block.
- `capacity` - аргумент функции; конкретный смысл задаётся pattern match/guard `capacity`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 892: `defp encode_header`

```elixir
defp encode_header(header) do
```

**Роль.** кодирует данные в durable binary/term представление.

**Параметры.**

- `header` - часть `.cidx` layout: header/table/slot/block.

### line 904: `defp encode_patch_header_writes`

```elixir
defp encode_patch_header_writes(header) do
```

**Роль.** кодирует данные в durable binary/term представление.

**Параметры.**

- `header` - часть `.cidx` layout: header/table/slot/block.

### line 920: `defp encode_header_body`

```elixir
defp encode_header_body(header) do
```

**Роль.** кодирует данные в durable binary/term представление.

**Параметры.**

- `header` - часть `.cidx` layout: header/table/slot/block.

### line 951: `defp empty_header`

```elixir
defp empty_header, do: :binary.copy(<<0>>, @header_size)
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.** Нет явных параметров.

### line 953: `defp decode_header`

```elixir
defp decode_header(body) when byte_size(body) >= @blocks_offset do
```

**Роль.** декодирует durable binary/term представление.

**Параметры.**

- `body` - binary payload/bytes/CRC для durable формата или IO.

### line 962: `defp decode_header`

```elixir
defp decode_header(_body), do: :error
```

**Роль.** декодирует durable binary/term представление.

**Параметры.**

- `body` - binary payload/bytes/CRC для durable формата или IO.

### line 964: `defp decode_headers`

```elixir
defp decode_headers(body) do
```

**Роль.** декодирует durable binary/term представление.

**Параметры.**

- `body` - binary payload/bytes/CRC для durable формата или IO.

### line 975: `defp decode_header_slot`

```elixir
defp decode_header_slot( << @header_magic::binary, @version::unsigned-big-integer-size(16), slot::unsigned-big-integer-size(16), generation::unsigned-big-integer-size(64), capacity::unsigned-big-integer-size(32), retention_hours::unsigned-big-integer-size(32), @block_size::unsigned-big-integer-size(32), created_at_unix::signed-big-integer-size(64), updated_at_unix::signed-big-integer-size(64), from_unix_ms::signed-big-integer-size(64), to_unix_ms::signed-big-integer-size(64), latest_segment_unix_ms::signed-big-integer-size(64), hour_count::unsigned-big-integer-size(32), segment_count::unsigned-big-integer-size(64), bytes::unsigned-big-integer-size(64), retention_pending_count::unsigned-big-integer-size(32), flags::unsigned-big-integer-size(32), table_bytes::unsigned-big-integer-size(32), table_crc::unsigned-big-integer-size(32), rest::binary >> = header ) when slot in [0, 1] and capacity > 0 and table_bytes == capacity * @table_entry_size and byte_size(rest) >= table_bytes + 4 do
```

**Роль.** декодирует durable binary/term представление.

**Параметры.**

- `<< @header_magic::binary` - часть `.cidx` layout: header/table/slot/block.
- `@version::unsigned-big-integer-size(16)` - аргумент функции; конкретный смысл задаётся pattern match/guard `@version::unsigned-big-integer-size(16)`.
- `slot` - часть `.cidx` layout: header/table/slot/block.
- `generation` - аргумент функции; конкретный смысл задаётся pattern match/guard `generation::unsigned-big-integer-size(64)`.
- `capacity` - аргумент функции; конкретный смысл задаётся pattern match/guard `capacity::unsigned-big-integer-size(32)`.
- `retention_hours` - hour key/path/update/placement для CameraIndex.
- `@block_size::unsigned-big-integer-size(32)` - часть `.cidx` layout: header/table/slot/block.
- `created_at_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `created_at_unix::signed-big-integer-size(64)`.
- `updated_at_unix` - аргумент функции; конкретный смысл задаётся pattern match/guard `updated_at_unix::signed-big-integer-size(64)`.
- `from_unix_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `from_unix_ms::signed-big-integer-size(64)`.
- `to_unix_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `to_unix_ms::signed-big-integer-size(64)`.
- `latest_segment_unix_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `latest_segment_unix_ms::signed-big-integer-size(64)`.
- `hour_count` - hour key/path/update/placement для CameraIndex.
- `segment_count` - аргумент функции; конкретный смысл задаётся pattern match/guard `segment_count::unsigned-big-integer-size(64)`.
- `bytes` - binary payload/bytes/CRC для durable формата или IO.
- `retention_pending_count` - аргумент функции; конкретный смысл задаётся pattern match/guard `retention_pending_count::unsigned-big-integer-size(32)`.
- `flags` - временной параметр/возраст/задержка в миллисекундах.
- `table_bytes` - часть `.cidx` layout: header/table/slot/block.
- `table_crc` - часть `.cidx` layout: header/table/slot/block.
- `rest` - аргумент функции; конкретный смысл задаётся pattern match/guard `rest::binary >> = header`.

### line 1037: `defp decode_header_slot`

```elixir
defp decode_header_slot(_header), do: :error
```

**Роль.** декодирует durable binary/term представление.

**Параметры.**

- `header` - часть `.cidx` layout: header/table/slot/block.

### line 1039: `defp encode_table_entries`

```elixir
defp encode_table_entries(entries, capacity) do
```

**Роль.** кодирует данные в durable binary/term представление.

**Параметры.**

- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `entries`.
- `capacity` - аргумент функции; конкретный смысл задаётся pattern match/guard `capacity`.

### line 1051: `defp encode_table_entry`

```elixir
defp encode_table_entry(entry) do
```

**Роль.** кодирует данные в durable binary/term представление.

**Параметры.**

- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `entry`.

### line 1068: `defp decode_table`

```elixir
defp decode_table(table) when rem(byte_size(table), @table_entry_size) == 0 do
```

**Роль.** декодирует durable binary/term представление.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.

### line 1074: `defp decode_table`

```elixir
defp decode_table(_table), do: :error
```

**Роль.** декодирует durable binary/term представление.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.

### line 1076: `defp decode_table_entries`

```elixir
defp decode_table_entries(<<>>, acc), do: Enum.reverse(acc)
```

**Роль.** декодирует durable binary/term представление.

**Параметры.**

- `<<>>` - аргумент функции; конкретный смысл задаётся pattern match/guard `<<>>`.
- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `acc`.

### line 1078: `defp decode_table_entries`

```elixir
defp decode_table_entries( << state::unsigned-big-integer-size(8), block_index::unsigned-big-integer-size(32), epoch_hour::signed-big-integer-size(64), hour_generation::unsigned-big-integer-size(64), block_crc::unsigned-big-integer-size(32), from_unix_ms::signed-big-integer-size(64), to_unix_ms::signed-big-integer-size(64), latest_segment_unix_ms::signed-big-integer-size(64), segment_count::unsigned-big-integer-size(32), retention_pending::unsigned-big-integer-size(8), bytes::unsigned-big-integer-size(64), _padding::unsigned-big-integer-size(16), rest::binary >>, acc ) do
```

**Роль.** декодирует durable binary/term представление.

**Параметры.**

- `<< state::unsigned-big-integer-size(8)` - аргумент функции; конкретный смысл задаётся pattern match/guard `<< state::unsigned-big-integer-size(8)`.
- `block_index` - index map/path или durable index representation.
- `epoch_hour` - hour key/path/update/placement для CameraIndex.
- `hour_generation` - hour key/path/update/placement для CameraIndex.
- `block_crc` - часть `.cidx` layout: header/table/slot/block.
- `from_unix_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `from_unix_ms::signed-big-integer-size(64)`.
- `to_unix_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `to_unix_ms::signed-big-integer-size(64)`.
- `latest_segment_unix_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `latest_segment_unix_ms::signed-big-integer-size(64)`.
- `segment_count` - аргумент функции; конкретный смысл задаётся pattern match/guard `segment_count::unsigned-big-integer-size(32)`.
- `retention_pending` - аргумент функции; конкретный смысл задаётся pattern match/guard `retention_pending::unsigned-big-integer-size(8)`.
- `bytes` - binary payload/bytes/CRC для durable формата или IO.
- `padding` - аргумент функции; конкретный смысл задаётся pattern match/guard `_padding::unsigned-big-integer-size(16)`.
- `rest` - аргумент функции; конкретный смысл задаётся pattern match/guard `rest::binary >>`.
- `acc` - аргумент функции; конкретный смысл задаётся pattern match/guard `acc`.

### line 1113: `defp encode_blocks`

```elixir
defp encode_blocks(blocks, capacity) do
```

**Роль.** кодирует данные в durable binary/term представление.

**Параметры.**

- `blocks` - часть `.cidx` layout: header/table/slot/block.
- `capacity` - аргумент функции; конкретный смысл задаётся pattern match/guard `capacity`.

### line 1123: `defp encode_block`

```elixir
defp encode_block(nil), do: empty_block()
```

**Роль.** кодирует данные в durable binary/term представление.

**Параметры.**

- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.

### line 1125: `defp encode_block`

```elixir
defp encode_block(block) do
```

**Роль.** кодирует данные в durable binary/term представление.

**Параметры.**

- `block` - часть `.cidx` layout: header/table/slot/block.

### line 1155: `defp empty_block`

```elixir
defp empty_block, do: :binary.copy(<<0>>, @block_size)
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.** Нет явных параметров.

### line 1157: `defp decode_block`

```elixir
defp decode_block(body, %{block_index: block_index, block_crc: expected_crc}) when is_integer(block_index) and block_index >= 0 do
```

**Роль.** декодирует durable binary/term представление.

**Параметры.**

- `body` - binary payload/bytes/CRC для durable формата или IO.
- `%{block_index: block_index, block_crc: expected_crc}` - index map/path или durable index representation.

### line 1171: `defp decode_block`

```elixir
defp decode_block(_body, _entry), do: :error
```

**Роль.** декодирует durable binary/term представление.

**Параметры.**

- `body` - binary payload/bytes/CRC для durable формата или IO.
- `entry` - аргумент функции; конкретный смысл задаётся pattern match/guard `_entry`.

### line 1173: `defp decode_block_payload`

```elixir
defp decode_block_payload( << @block_magic::binary, @version::unsigned-big-integer-size(16), @state_present::unsigned-big-integer-size(8), retention_pending::unsigned-big-integer-size(8), epoch_hour::signed-big-integer-size(64), generation::unsigned-big-integer-size(64), from_unix_ms::signed-big-integer-size(64), to_unix_ms::signed-big-integer-size(64), latest_segment_unix_ms::signed-big-integer-size(64), segment_count::unsigned-big-integer-size(32), bytes::unsigned-big-integer-size(64), _reserved1::unsigned-big-integer-size(8), _reserved2::unsigned-big-integer-size(32), coverage_bitmap::binary-size(@coverage_bitmap_bytes), crc::unsigned-big-integer-size(32), padding::binary >> = block ) do
```

**Роль.** декодирует durable binary/term представление.

**Параметры.**

- `<< @block_magic::binary` - часть `.cidx` layout: header/table/slot/block.
- `@version::unsigned-big-integer-size(16)` - аргумент функции; конкретный смысл задаётся pattern match/guard `@version::unsigned-big-integer-size(16)`.
- `@state_present::unsigned-big-integer-size(8)` - аргумент функции; конкретный смысл задаётся pattern match/guard `@state_present::unsigned-big-integer-size(8)`.
- `retention_pending` - аргумент функции; конкретный смысл задаётся pattern match/guard `retention_pending::unsigned-big-integer-size(8)`.
- `epoch_hour` - hour key/path/update/placement для CameraIndex.
- `generation` - аргумент функции; конкретный смысл задаётся pattern match/guard `generation::unsigned-big-integer-size(64)`.
- `from_unix_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `from_unix_ms::signed-big-integer-size(64)`.
- `to_unix_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `to_unix_ms::signed-big-integer-size(64)`.
- `latest_segment_unix_ms` - аргумент функции; конкретный смысл задаётся pattern match/guard `latest_segment_unix_ms::signed-big-integer-size(64)`.
- `segment_count` - аргумент функции; конкретный смысл задаётся pattern match/guard `segment_count::unsigned-big-integer-size(32)`.
- `bytes` - binary payload/bytes/CRC для durable формата или IO.
- `reserved1` - аргумент функции; конкретный смысл задаётся pattern match/guard `_reserved1::unsigned-big-integer-size(8)`.
- `reserved2` - аргумент функции; конкретный смысл задаётся pattern match/guard `_reserved2::unsigned-big-integer-size(32)`.
- `coverage_bitmap` - аргумент функции; конкретный смысл задаётся pattern match/guard `coverage_bitmap::binary-size(@coverage_bitmap_bytes)`.
- `crc` - binary payload/bytes/CRC для durable формата или IO.
- `padding` - аргумент функции; конкретный смысл задаётся pattern match/guard `padding::binary >> = block`.

### line 1214: `defp decode_block_payload`

```elixir
defp decode_block_payload(_block), do: :error
```

**Роль.** декодирует durable binary/term представление.

**Параметры.**

- `block` - часть `.cidx` layout: header/table/slot/block.

### line 1216: `defp decode_block_event_summary`

```elixir
defp decode_block_event_summary(<< @block_event_summary_magic::binary, size::unsigned-big-integer-size(32), rest::binary >>) when byte_size(rest) >= size do
```

**Роль.** декодирует durable binary/term представление.

**Параметры.**

- `<< @block_event_summary_magic::binary` - агрегированный summary камеры/часа без полного списка сегментов.
- `size` - аргумент функции; конкретный смысл задаётся pattern match/guard `size::unsigned-big-integer-size(32)`.
- `rest` - аргумент функции; конкретный смысл задаётся pattern match/guard `rest::binary >>`.

### line 1232: `defp decode_block_event_summary`

```elixir
defp decode_block_event_summary(_padding), do: nil
```

**Роль.** декодирует durable binary/term представление.

**Параметры.**

- `padding` - аргумент функции; конкретный смысл задаётся pattern match/guard `_padding`.

### line 1234: `defp normalize_event_summary`

```elixir
defp normalize_event_summary(%{ count: count, from_unix_ms: from_ms, to_unix_ms: to_ms, duration_ms: duration_ms, bytes: bytes }) when is_integer(count) and count > 0 and is_integer(from_ms) and is_integer(to_ms) and to_ms > from_ms do
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `%{ count: count, from_unix_ms: from_ms, to_unix_ms: to_ms, duration_ms: duration_ms, bytes: bytes }` - binary payload/bytes/CRC для durable формата или IO.

### line 1252: `defp normalize_event_summary`

```elixir
defp normalize_event_summary(_event_summary), do: nil
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `event_summary` - агрегированный summary камеры/часа без полного списка сегментов.

### line 1254: `defp block_from_placement`

```elixir
defp block_from_placement(hour_key, epoch_hour, placement) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `hour_key` - hour key/path/update/placement для CameraIndex.
- `epoch_hour` - hour key/path/update/placement для CameraIndex.
- `placement` - CameraIndex placement записи часа на volume.

### line 1272: `defp block_from_update`

```elixir
defp block_from_update(hour_key, epoch_hour, %{hour_index: hour_index}) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `hour_key` - hour key/path/update/placement для CameraIndex.
- `epoch_hour` - hour key/path/update/placement для CameraIndex.
- `%{hour_index: hour_index}` - hour key/path/update/placement для CameraIndex.

### line 1288: `defp table_entry_from_block`

```elixir
defp table_entry_from_block(state, slot, block) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `state` - внутреннее состояние GenServer/materializer/cache.
- `slot` - часть `.cidx` layout: header/table/slot/block.
- `block` - часть `.cidx` layout: header/table/slot/block.

### line 1306: `defp deleted_table_entry`

```elixir
defp deleted_table_entry(epoch_hour, slot) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `epoch_hour` - hour key/path/update/placement для CameraIndex.
- `slot` - часть `.cidx` layout: header/table/slot/block.

### line 1322: `defp empty_table_entry`

```elixir
defp empty_table_entry(slot) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `slot` - часть `.cidx` layout: header/table/slot/block.

### line 1338: `defp block_crc`

```elixir
defp block_crc(encoded_block) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `encoded_block` - часть `.cidx` layout: header/table/slot/block.

### line 1346: `defp placement_from_block`

```elixir
defp placement_from_block(camera, writer_id, hour_key, block) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `camera` - имя камеры, camera summary или camera-level delta.
- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `writer_id`.
- `hour_key` - hour key/path/update/placement для CameraIndex.
- `block` - часть `.cidx` layout: header/table/slot/block.

### line 1375: `defp index_from_layout`

```elixir
defp index_from_layout(index, header, table_entries, blocks) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index` - index map/path или durable index representation.
- `header` - часть `.cidx` layout: header/table/slot/block.
- `table_entries` - часть `.cidx` layout: header/table/slot/block.
- `blocks` - часть `.cidx` layout: header/table/slot/block.

### line 1415: `defp summary_index_from_header`

```elixir
defp summary_index_from_header(header, volume_id, camera, writer_id) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `header` - часть `.cidx` layout: header/table/slot/block.
- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `writer_id` - аргумент функции; конкретный смысл задаётся pattern match/guard `writer_id`.

### line 1435: `defp layout_from`

```elixir
defp layout_from(header, table_entries) when is_map(header) and is_list(table_entries) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `header` - часть `.cidx` layout: header/table/slot/block.
- `table_entries` - часть `.cidx` layout: header/table/slot/block.

### line 1448: `defp by_epoch`

```elixir
defp by_epoch(table_entries) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table_entries` - часть `.cidx` layout: header/table/slot/block.

### line 1460: `defp reusable_slots`

```elixir
defp reusable_slots(table_entries, state) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table_entries` - часть `.cidx` layout: header/table/slot/block.
- `state` - внутреннее состояние GenServer/materializer/cache.

### line 1469: `defp get_layout_cache`

```elixir
defp get_layout_cache(path) when is_binary(path) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.

### line 1494: `defp put_layout_cache`

```elixir
defp put_layout_cache(path, %{header: header, table_entries: table_entries} = layout) when is_binary(path) and is_map(header) and is_list(table_entries) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `%{header: header, table_entries: table_entries}` - часть `.cidx` layout: header/table/slot/block.

### line 1521: `defp invalidate_layout_cache`

```elixir
defp invalidate_layout_cache(path) when is_binary(path) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.

### line 1527: `defp compact_layout_cache`

```elixir
defp compact_layout_cache(%{header: %{table: table} = header}) when is_binary(table) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{header: %{table: table}` - часть `.cidx` layout: header/table/slot/block.

### line 1540: `defp compact_layout_cache`

```elixir
defp compact_layout_cache(_layout), do: :error
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `layout` - часть `.cidx` layout: header/table/slot/block.

### line 1542: `defp expand_cached_layout`

```elixir
defp expand_cached_layout(%{header: _header, table_entries: _table_entries} = layout) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{header: _header, table_entries: _table_entries}` - часть `.cidx` layout: header/table/slot/block.

### line 1546: `defp expand_cached_layout`

```elixir
defp expand_cached_layout( {@layout_cache_marker, 1, slot, generation, capacity, retention_hours, created_at_unix, updated_at_unix, from_unix_ms, to_unix_ms, latest_segment_unix_ms, hour_count, segment_count, bytes, retention_pending_count, flags, table} ) when is_integer(slot) and slot in [0, 1] and is_integer(capacity) and capacity > 0 and is_binary(table) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `{@layout_cache_marker, 1, slot, generation, capacity, retention_hours, created_at_unix, updated_at_unix, from_unix_ms, to_unix_ms, latest_segment_unix_ms, hour_count, segment_count, bytes, retention_pending_count, flags, table}` - hour key/path/update/placement для CameraIndex.

### line 1577: `defp expand_cached_layout`

```elixir
defp expand_cached_layout(_cached_layout), do: :error
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `cached_layout` - часть `.cidx` layout: header/table/slot/block.

### line 1579: `defp normalize_hours`

```elixir
defp normalize_hours(hours) when is_map(hours) do
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `hours` - hour key/path/update/placement для CameraIndex.

### line 1587: `defp normalize_hours`

```elixir
defp normalize_hours(_hours), do: %{}
```

**Роль.** нормализует входные данные в canonical internal representation.

**Параметры.**

- `hours` - hour key/path/update/placement для CameraIndex.

### line 1589: `defp deleted_hour_keys`

```elixir
defp deleted_hour_keys(%{deleted_hours: %MapSet{} = hour_keys}), do: hour_keys
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{deleted_hours: %MapSet{}` - hour key/path/update/placement для CameraIndex.

### line 1591: `defp deleted_hour_keys`

```elixir
defp deleted_hour_keys(%{deleted_hours: hour_keys}) when is_list(hour_keys), do: MapSet.new(hour_keys)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{deleted_hours: hour_keys}` - hour key/path/update/placement для CameraIndex.

### line 1594: `defp deleted_hour_keys`

```elixir
defp deleted_hour_keys(_index), do: MapSet.new()
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `index` - index map/path или durable index representation.

### line 1596: `defp maybe_put_deleted_hours`

```elixir
defp maybe_put_deleted_hours(index, deleted) do
```

**Роль.** условно выполняет repair/cache/materialization шаг.

**Параметры.**

- `index` - index map/path или durable index representation.
- `deleted` - аргумент функции; конкретный смысл задаётся pattern match/guard `deleted`.

### line 1604: `defp capacity_for`

```elixir
defp capacity_for(entries, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `entries`.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1619: `defp retention_hours`

```elixir
defp retention_hours(opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1626: `defp safety_hours`

```elixir
defp safety_hours(opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1639: `defp layout_cache_enabled?`

```elixir
defp layout_cache_enabled? do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 1643: `defp layout_cache_ttl_ms`

```elixir
defp layout_cache_ttl_ms do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 1651: `defp layout_cache_max_size`

```elixir
defp layout_cache_max_size do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 1659: `defp coverage_bitmap_from_ranges`

```elixir
defp coverage_bitmap_from_ranges(hour_key, ranges) when is_list(ranges) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `hour_key` - hour key/path/update/placement для CameraIndex.
- `ranges` - аргумент функции; конкретный смысл задаётся pattern match/guard `ranges`.

### line 1669: `defp coverage_bitmap_from_ranges`

```elixir
defp coverage_bitmap_from_ranges(_hour_key, _ranges), do: empty_coverage_bitmap()
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `hour_key` - hour key/path/update/placement для CameraIndex.
- `ranges` - аргумент функции; конкретный смысл задаётся pattern match/guard `_ranges`.

### line 1671: `defp coverage_bitmap_from_second_bounds`

```elixir
defp coverage_bitmap_from_second_bounds(bounds) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `bounds` - аргумент функции; конкретный смысл задаётся pattern match/guard `bounds`.

### line 1687: `defp set_coverage_bit`

```elixir
defp set_coverage_bit(second, bits), do: bits ||| 1 <<< (@coverage_seconds - 1 - second)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `second` - аргумент функции; конкретный смысл задаётся pattern match/guard `second`.
- `bits` - аргумент функции; конкретный смысл задаётся pattern match/guard `bits`.

### line 1689: `defp range_second_bounds`

```elixir
defp range_second_bounds(%{from: from, duration: duration}, hour_start_unix) when is_number(from) and is_number(duration) and duration > 0 do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `%{from: from, duration: duration}` - аргумент функции; конкретный смысл задаётся pattern match/guard `%{from: from, duration: duration}`.
- `hour_start_unix` - hour key/path/update/placement для CameraIndex.

### line 1694: `defp range_second_bounds`

```elixir
defp range_second_bounds(_range, _hour_start_unix), do: []
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `range` - аргумент функции; конкретный смысл задаётся pattern match/guard `_range`.
- `hour_start_unix` - hour key/path/update/placement для CameraIndex.

### line 1696: `defp ranges_from_coverage_bitmap`

```elixir
defp ranges_from_coverage_bitmap(hour_key, bitmap) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `hour_key` - hour key/path/update/placement для CameraIndex.
- `bitmap` - аргумент функции; конкретный смысл задаётся pattern match/guard `bitmap`.

### line 1705: `defp ranges_from_coverage_bits`

```elixir
defp ranges_from_coverage_bits(bits, hour_start_unix) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `bits` - аргумент функции; конкретный смысл задаётся pattern match/guard `bits`.
- `hour_start_unix` - hour key/path/update/placement для CameraIndex.

### line 1721: `defp coverage_bit_set?`

```elixir
defp coverage_bit_set?(bits, second), do: (bits &&& 1 <<< (@coverage_seconds - 1 - second)) != 0
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `bits` - аргумент функции; конкретный смысл задаётся pattern match/guard `bits`.
- `second` - аргумент функции; конкретный смысл задаётся pattern match/guard `second`.

### line 1724: `defp close_coverage_range`

```elixir
defp close_coverage_range(ranges, nil, _end_second, _hour_start_unix), do: {ranges, nil}
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `ranges` - аргумент функции; конкретный смысл задаётся pattern match/guard `ranges`.
- `nil` - аргумент функции; конкретный смысл задаётся pattern match/guard `nil`.
- `end_second` - аргумент функции; конкретный смысл задаётся pattern match/guard `_end_second`.
- `hour_start_unix` - hour key/path/update/placement для CameraIndex.

### line 1726: `defp close_coverage_range`

```elixir
defp close_coverage_range(ranges, start_second, end_second, hour_start_unix) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `ranges` - аргумент функции; конкретный смысл задаётся pattern match/guard `ranges`.
- `start_second` - аргумент функции; конкретный смысл задаётся pattern match/guard `start_second`.
- `end_second` - аргумент функции; конкретный смысл задаётся pattern match/guard `end_second`.
- `hour_start_unix` - hour key/path/update/placement для CameraIndex.

### line 1731: `defp hour_start_unix`

```elixir
defp hour_start_unix(hour_key) when is_binary(hour_key) do
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `hour_key` - hour key/path/update/placement для CameraIndex.

### line 1751: `defp hour_start_unix`

```elixir
defp hour_start_unix(_hour_key), do: :error
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `hour_key` - hour key/path/update/placement для CameraIndex.

### line 1753: `defp epoch_hour_for_key`

```elixir
defp epoch_hour_for_key(hour_key) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `hour_key` - hour key/path/update/placement для CameraIndex.

### line 1760: `defp hour_key_from_epoch_hour`

```elixir
defp hour_key_from_epoch_hour(epoch_hour) when is_integer(epoch_hour) and epoch_hour >= 0 do
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `epoch_hour` - hour key/path/update/placement для CameraIndex.

### line 1777: `defp hour_key_from_epoch_hour`

```elixir
defp hour_key_from_epoch_hour(_epoch_hour), do: "1970/01/01/00"
```

**Роль.** работает с hour-level placement/update state.

**Параметры.**

- `epoch_hour` - hour key/path/update/placement для CameraIndex.

### line 1779: `defp pad_int`

```elixir
defp pad_int(value, width), do: value |> Integer.to_string() |> String.pad_leading(width, "0")
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `value` - входное значение для нормализации/валидации.
- `width` - аргумент функции; конкретный смысл задаётся pattern match/guard `width`.

### line 1781: `defp write_payload`

```elixir
defp write_payload(path, payload, opts) do
```

**Роль.** пишет durable данные и обновляет cache/metrics.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `payload` - binary payload/bytes/CRC для durable формата или IO.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1798: `defp ensure_parent`

```elixir
defp ensure_parent(path, opts) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `path` - filesystem path/root для index или media files.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 1806: `defp empty_coverage_bitmap`

```elixir
defp empty_coverage_bitmap, do: :binary.copy(<<0>>, @coverage_bitmap_bytes)
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.** Нет явных параметров.

### line 1808: `defp min_present_value`

```elixir
defp min_present_value(entries, key) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `entries`.
- `key` - key или список keys для cache/index lookup.

### line 1815: `defp max_present_value`

```elixir
defp max_present_value(entries, key) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `entries`.
- `key` - key или список keys для cache/index lookup.

### line 1822: `defp sum_present_value`

```elixir
defp sum_present_value(entries, key) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `entries` - аргумент функции; конкретный смысл задаётся pattern match/guard `entries`.
- `key` - key или список keys для cache/index lookup.

### line 1826: `defp bool_u8`

```elixir
defp bool_u8(true), do: 1
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `true` - аргумент функции; конкретный смысл задаётся pattern match/guard `true`.

### line 1827: `defp bool_u8`

```elixir
defp bool_u8(false), do: 0
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `false` - аргумент функции; конкретный смысл задаётся pattern match/guard `false`.

### line 1829: `defp next_slot`

```elixir
defp next_slot(0), do: 1
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `0` - аргумент функции; конкретный смысл задаётся pattern match/guard `0`.

### line 1830: `defp next_slot`

```elixir
defp next_slot(_slot), do: 0
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `slot` - часть `.cidx` layout: header/table/slot/block.

### line 1832: `defp header_offset`

```elixir
defp header_offset(0), do: @header_a_offset
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `0` - аргумент функции; конкретный смысл задаётся pattern match/guard `0`.

### line 1833: `defp header_offset`

```elixir
defp header_offset(_slot), do: @header_b_offset
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `slot` - часть `.cidx` layout: header/table/slot/block.

### line 1835: `defp optional_i64`

```elixir
defp optional_i64(value) when is_integer(value), do: value
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1836: `defp optional_i64`

```elixir
defp optional_i64(_value), do: @nil_i64
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1838: `defp nullable_i64`

```elixir
defp nullable_i64(@nil_i64), do: nil
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `@nil_i64` - аргумент функции; конкретный смысл задаётся pattern match/guard `@nil_i64`.

### line 1839: `defp nullable_i64`

```elixir
defp nullable_i64(value), do: value
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1841: `defp integer_value`

```elixir
defp integer_value(value, _default) when is_integer(value) and value >= 0, do: value
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `value` - входное значение для нормализации/валидации.
- `default` - аргумент функции; конкретный смысл задаётся pattern match/guard `_default`.

### line 1842: `defp integer_value`

```elixir
defp integer_value(_value, default), do: default
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `value` - входное значение для нормализации/валидации.
- `default` - аргумент функции; конкретный смысл задаётся pattern match/guard `default`.

### line 1844: `defp generation_now`

```elixir
defp generation_now, do: System.system_time(:millisecond)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.** Нет явных параметров.

### line 1846: `defp floor_number`

```elixir
defp floor_number(value) when is_integer(value), do: value
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1847: `defp floor_number`

```elixir
defp floor_number(value) when is_float(value), do: floor(value)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1849: `defp ceil_number`

```elixir
defp ceil_number(value) when is_integer(value), do: value
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1850: `defp ceil_number`

```elixir
defp ceil_number(value) when is_float(value), do: ceil(value)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `value` - входное значение для нормализации/валидации.

### line 1852: `defp drop_nil_values`

```elixir
defp drop_nil_values(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `map` - аргумент функции; конкретный смысл задаётся pattern match/guard `map`.

### line 1854: `defp map_value`

```elixir
defp map_value(map, key) when is_map(map) and is_atom(key), do: Map.get(map, key) || Map.get(map, Atom.to_string(key))
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `map` - аргумент функции; конкретный смысл задаётся pattern match/guard `map`.
- `key` - key или список keys для cache/index lookup.

### line 1857: `defp map_value`

```elixir
defp map_value(_map, _key), do: nil
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `map` - аргумент функции; конкретный смысл задаётся pattern match/guard `_map`.
- `key` - key или список keys для cache/index lookup.

### line 1859: `defp metric_time`

```elixir
defp metric_time(op, bytes, fun) when is_function(fun, 0) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `op` - аргумент функции; конкретный смысл задаётся pattern match/guard `op`.
- `bytes` - binary payload/bytes/CRC для durable формата или IO.
- `fun` - аргумент функции; конкретный смысл задаётся pattern match/guard `fun`.

### line 1866: `defp metric_record`

```elixir
defp metric_record(op, bytes, elapsed_us) when is_atom(op) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `op` - аргумент функции; конкретный смысл задаётся pattern match/guard `op`.
- `bytes` - binary payload/bytes/CRC для durable формата или IO.
- `elapsed_us` - аргумент функции; конкретный смысл задаётся pattern match/guard `elapsed_us`.

### line 1878: `defp metric_incr`

```elixir
defp metric_incr(key), do: :ets.update_counter(ensure_metrics_table(), key, {2, 1}, {key, 0})
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `key` - key или список keys для cache/index lookup.

### line 1880: `defp metric_incr_by`

```elixir
defp metric_incr_by(_key, value) when not is_integer(value) or value <= 0, do: :ok
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `key` - key или список keys для cache/index lookup.
- `value` - входное значение для нормализации/валидации.

### line 1882: `defp metric_incr_by`

```elixir
defp metric_incr_by(key, value), do: :ets.update_counter(ensure_metrics_table(), key, {2, value}, {key, 0})
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `key` - key или список keys для cache/index lookup.
- `value` - входное значение для нормализации/валидации.

### line 1885: `defp metric_put_max`

```elixir
defp metric_put_max(table, key, value) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `key` - key или список keys для cache/index lookup.
- `value` - входное значение для нормализации/валидации.

### line 1892: `defp metric_op_stats`

```elixir
defp metric_op_stats(table, op) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `op` - аргумент функции; конкретный смысл задаётся pattern match/guard `op`.

### line 1906: `defp metric_value`

```elixir
defp metric_value(table, key) do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `table` - часть `.cidx` layout: header/table/slot/block.
- `key` - key или список keys для cache/index lookup.

### line 1913: `defp layout_cache_stats`

```elixir
defp layout_cache_stats(metrics_table) do
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `metrics_table` - часть `.cidx` layout: header/table/slot/block.

### line 1933: `defp ensure_metrics_table`

```elixir
defp ensure_metrics_table do
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `do` - аргумент функции; конкретный смысл задаётся pattern match/guard `do`.

### line 1947: `defp elapsed_us`

```elixir
defp elapsed_us(started_us), do: max(System.monotonic_time(:microsecond) - started_us, 0)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `started_us` - аргумент функции; конкретный смысл задаётся pattern match/guard `started_us`.

### line 1948: `defp us_to_ms`

```elixir
defp us_to_ms(us) when is_integer(us), do: div(us, 1_000)
```

**Роль.** внутренний helper index/materializer модуля.

**Параметры.**

- `us` - аргумент функции; конкретный смысл задаётся pattern match/guard `us`.
