# `SesameDvr.Storage.CameraIndexDurableStateCache`

Thin facade над CameraIndexCache для чтения dirty volume deltas VolumeIndexMaterializer-ом.

- Исходник: `lib/sesame_dvr/storage/camera_index_durable_state_cache.ex`
- Функций/клауза: 5

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Thin facade над CameraIndexCache для чтения dirty volume deltas VolumeIndexMaterializer-ом. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в каскаде индексов.

## Функции

### line 6: `def mark_volume_index_pending`

```elixir
def mark_volume_index_pending(volume_id, camera, volume_root, opts \\ []), do: CameraIndexCache.mark_volume_index_pending(volume_id, camera, volume_root, opts)
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `volume_root` - storage volume, volume id/root или volume-level key.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 9: `def volume_delta_keys`

```elixir
def volume_delta_keys(opts \\ []), do: CameraIndexCache.volume_delta_keys(opts)
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 10: `def volume_delta_volume_keys`

```elixir
def volume_delta_volume_keys(opts \\ []), do: CameraIndexCache.volume_delta_volume_keys(opts)
```

**Роль.** работает с volume-level index/update state.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 11: `def volume_delta_stats`

```elixir
def volume_delta_stats(opts \\ []), do: CameraIndexCache.volume_delta_stats(opts)
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 13: `def ack_volume_index_delta`

```elixir
def ack_volume_index_delta(volume_id, camera, generation, opts \\ []), do: CameraIndexCache.ack_volume_index_delta(volume_id, camera, generation, opts)
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `generation` - аргумент функции; конкретный смысл задаётся pattern match/guard `generation`.
- `opts` - keyword/options map с writer/cache/runtime flags.
