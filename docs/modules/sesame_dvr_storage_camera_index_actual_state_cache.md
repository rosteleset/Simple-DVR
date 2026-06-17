# `SesameDvr.Storage.CameraIndexActualStateCache`

Thin facade над HourIndexCache для чтения dirty camera deltas CameraIndexMaterializer-ом.

- Исходник: `lib/sesame_dvr/storage/camera_index_actual_state_cache.ex`
- Функций/клауза: 5

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Thin facade над HourIndexCache для чтения dirty camera deltas CameraIndexMaterializer-ом. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в каскаде индексов.

## Функции

### line 6: `def pending_keys`

```elixir
def pending_keys(opts \\ []), do: HourIndexCache.camera_delta_keys(opts)
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 8: `def pending_key_age_stats`

```elixir
def pending_key_age_stats(keys, opts \\ []), do: HourIndexCache.camera_delta_key_age_stats(keys, opts)
```

**Роль.** создаёт или обновляет статистику операции.

**Параметры.**

- `keys` - key или список keys для cache/index lookup.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 11: `def delta`

```elixir
def delta(volume_id, camera, opts \\ []), do: HourIndexCache.camera_delta(volume_id, camera, opts)
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `opts` - keyword/options map с writer/cache/runtime flags.

### line 14: `def stats`

```elixir
def stats(opts \\ []), do: HourIndexCache.camera_delta_stats(opts)
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `opts` - keyword/options map с writer/cache/runtime flags.

### line 16: `def ack_delta`

```elixir
def ack_delta(volume_id, camera, generation, opts \\ []), do: HourIndexCache.ack_camera_delta(volume_id, camera, generation, opts)
```

**Роль.** публичная функция index/materializer модуля.

**Параметры.**

- `volume_id` - storage volume, volume id/root или volume-level key.
- `camera` - имя камеры, camera summary или camera-level delta.
- `generation` - аргумент функции; конкретный смысл задаётся pattern match/guard `generation`.
- `opts` - keyword/options map с writer/cache/runtime flags.
