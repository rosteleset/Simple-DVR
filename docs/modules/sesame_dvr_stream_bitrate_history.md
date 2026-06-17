# `SesameDvr.StreamBitrateHistory`

History bitrate/write metrics per stream.

- Исходник: `lib/sesame_dvr/stream_bitrate_history.ex`
- Функций/клауза: 74

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

History bitrate/write metrics per stream. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в streams/bulk pipeline.

## Функции

### line 24: `def start_link`

```elixir
def start_link(opts \\ []) do
```

**Роль.** запускает GenServer/store процесс модуля.

**Параметры.**

- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 28: `def history`

```elixir
def history(range \\ @default_range) do
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `range` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 32: `def history_json`

```elixir
def history_json(range \\ @default_range, opts \\ []) do
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `range` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 36: `def record_now`

```elixir
def record_now do
```

**Роль.** публичная функция Streams модуля.

**Параметры.**

- Нет явных параметров.

### line 40: `def sample_from_counters`

```elixir
def sample_from_counters( current_counters, previous_counters, previous_unix_ms, now_ms, opts \\ [] )
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `current_counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous_counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous_unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 100: `def init`

```elixir
def init(opts) do
```

**Роль.** callback GenServer/OTP lifecycle для stream/bulk/history состояния.

**Параметры.**

- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 147: `def handle_call`

```elixir
def handle_call({:history, range}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для stream/bulk/history состояния.

**Параметры.**

- `{:history, range}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/bulk/history store.

### line 152: `def handle_call`

```elixir
def handle_call({:history_json, range, opts}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для stream/bulk/history состояния.

**Параметры.**

- `{:history_json, range, opts}` - keyword/options map с stream/bulk/runtime flags.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/bulk/history store.

### line 159: `def handle_call`

```elixir
def handle_call(:record_now, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для stream/bulk/history состояния.

**Параметры.**

- `:record_now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/bulk/history store.

### line 165: `def handle_info`

```elixir
def handle_info(:sample, state) do
```

**Роль.** callback GenServer/OTP lifecycle для stream/bulk/history состояния.

**Параметры.**

- `:sample` - метрики bitrate/write history sample.
- `state` - состояние GenServer/bulk/history store.

### line 169: `defp schedule_sample`

```elixir
defp schedule_sample(state, delay_ms \\ nil) do
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `state` - состояние GenServer/bulk/history store.
- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 174: `defp record_sample`

```elixir
defp record_sample(state) do
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `state` - состояние GenServer/bulk/history store.

### line 213: `defp persist_sample`

```elixir
defp persist_sample(state, sample) do
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `state` - состояние GenServer/bulk/history store.
- `sample` - метрики bitrate/write history sample.

### line 230: `defp append_sample`

```elixir
defp append_sample(path, sample) do
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `sample` - метрики bitrate/write history sample.

### line 243: `defp rewrite_file`

```elixir
defp rewrite_file(state) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `state` - состояние GenServer/bulk/history store.

### line 264: `defp write_file`

```elixir
defp write_file(path, content, modes) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `content` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `modes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 282: `defp raw_write_file`

```elixir
defp raw_write_file(path, content, modes) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `content` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `modes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 290: `defp compact_sample`

```elixir
defp compact_sample(sample) do
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `sample` - метрики bitrate/write history sample.

### line 306: `defp compact_stream_sample`

```elixir
defp compact_stream_sample(stream) do
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `stream` - stream/camera name, config или runtime record.

### line 319: `defp response`

```elixir
defp response(state, range, opts) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `state` - состояние GenServer/bulk/history store.
- `range` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 345: `defp response_json`

```elixir
defp response_json(state, range, opts) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `state` - состояние GenServer/bulk/history store.
- `range` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 361: `defp history_max_points`

```elixir
defp history_max_points(opts) do
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `opts` - keyword/options map с stream/bulk/runtime flags.

### line 367: `defp normalize_history_max_points`

```elixir
defp normalize_history_max_points(nil), do: @default_history_json_max_points
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 368: `defp normalize_history_max_points`

```elixir
defp normalize_history_max_points(false), do: nil
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 370: `defp normalize_history_max_points`

```elixir
defp normalize_history_max_points(value) when is_integer(value) and value > 0 do
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 376: `defp normalize_history_max_points`

```elixir
defp normalize_history_max_points(_value), do: @default_history_json_max_points
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 378: `defp downsample_samples`

```elixir
defp downsample_samples(samples, nil), do: samples
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `samples` - метрики bitrate/write history sample.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 380: `defp downsample_samples`

```elixir
defp downsample_samples(samples, max_points) when is_integer(max_points) and max_points > 0 do
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `samples` - метрики bitrate/write history sample.
- `max_points` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 397: `defp bucket_representative_samples`

```elixir
defp bucket_representative_samples([]), do: []
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 398: `defp bucket_representative_samples`

```elixir
defp bucket_representative_samples([sample]), do: [sample]
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `[sample]` - метрики bitrate/write history sample.

### line 400: `defp bucket_representative_samples`

```elixir
defp bucket_representative_samples(samples) do
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `samples` - метрики bitrate/write history sample.

### line 404: `defp max_bitrate_sample`

```elixir
defp max_bitrate_sample(samples) do
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `samples` - метрики bitrate/write history sample.

### line 408: `defp latest_sample_key`

```elixir
defp latest_sample_key([]), do: nil
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 409: `defp latest_sample_key`

```elixir
defp latest_sample_key(samples), do: samples |> List.first() |> map_value(:unixMs)
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `samples` - метрики bitrate/write history sample.

### line 411: `defp load_samples`

```elixir
defp load_samples(path, retention_ms, detail_retention_ms, stream_limit) do
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `detail_retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stream_limit` - stream/camera name, config или runtime record.

### line 424: `defp decode_sample`

```elixir
defp decode_sample(line) do
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `line` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 431: `defp normalize_sample`

```elixir
defp normalize_sample(%{"t" => unix_ms} = map) do
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 447: `defp normalize_sample`

```elixir
defp normalize_sample(map) when is_map(map) do
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 468: `defp ensure_sample_collected_at`

```elixir
defp ensure_sample_collected_at(%{collectedAt: value} = sample) when is_binary(value), do: sample
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `sample` - метрики bitrate/write history sample.

### line 471: `defp ensure_sample_collected_at`

```elixir
defp ensure_sample_collected_at(%{unixMs: unix_ms} = sample), do: %{sample | collectedAt: iso8601_ms(unix_ms)}
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `sample` - метрики bitrate/write history sample.

### line 474: `defp normalize_stream_sample`

```elixir
defp normalize_stream_sample([ name, bitps, bps, delta_bytes, delta_segments, total_bytes, total_segments, last_ms ])
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `[ name, bitps, bps, delta_bytes, delta_segments, total_bytes, total_segments, last_ms ]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 497: `defp normalize_stream_sample`

```elixir
defp normalize_stream_sample(map) when is_map(map) do
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 510: `defp normalize_stream_sample`

```elixir
defp normalize_stream_sample(_other) do
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 523: `defp trim_samples`

```elixir
defp trim_samples(samples, retention_ms, detail_retention_ms, stream_limit) do
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `samples` - метрики bitrate/write history sample.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `detail_retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stream_limit` - stream/camera name, config или runtime record.

### line 532: `defp trim_sample_streams`

```elixir
defp trim_sample_streams(sample, now_ms, detail_retention_ms, stream_limit) do
```

**Роль.** обновляет или читает history bitrate/write metrics.

**Параметры.**

- `sample` - метрики bitrate/write history sample.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `detail_retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `stream_limit` - stream/camera name, config или runtime record.

### line 551: `defp limit_streams`

```elixir
defp limit_streams(streams, nil) when is_list(streams), do: streams
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `streams` - stream/camera name, config или runtime record.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 553: `defp limit_streams`

```elixir
defp limit_streams(streams, limit) when is_list(streams) and is_integer(limit) and limit >= 0 do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `streams` - stream/camera name, config или runtime record.
- `limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 557: `defp limit_streams`

```elixir
defp limit_streams(streams, _limit) when is_list(streams), do: streams
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `streams` - stream/camera name, config или runtime record.
- `_limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 558: `defp limit_streams`

```elixir
defp limit_streams(_streams, _limit), do: []
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_streams` - stream/camera name, config или runtime record.
- `_limit` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 560: `defp normalize_range`

```elixir
defp normalize_range(nil), do: normalize_range(@default_range)
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 562: `defp normalize_range`

```elixir
defp normalize_range(range) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `range` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 571: `defp counters_by_name`

```elixir
defp counters_by_name(counters) when is_list(counters) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 577: `defp counters_by_name`

```elixir
defp counters_by_name(_counters), do: %{}
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_counters` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 579: `defp normalize_counter`

```elixir
defp normalize_counter(%{name: name} = counter) when is_binary(name) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `counter` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 590: `defp normalize_counter`

```elixir
defp normalize_counter(%{"name" => name} = counter) when is_binary(name) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `counter` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 601: `defp normalize_counter`

```elixir
defp normalize_counter(_counter), do: []
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_counter` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 603: `defp normalize_previous_unix_ms`

```elixir
defp normalize_previous_unix_ms(previous_unix_ms, now_ms)
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `previous_unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 607: `defp normalize_previous_unix_ms`

```elixir
defp normalize_previous_unix_ms(_previous_unix_ms, now_ms), do: now_ms - 1
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_previous_unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 609: `defp non_negative_delta`

```elixir
defp non_negative_delta(current, previous) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 613: `defp rate_per_second`

```elixir
defp rate_per_second(value, interval_ms) when interval_ms > 0 do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `interval_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 617: `defp integer_value`

```elixir
defp integer_value(value) when is_integer(value), do: value
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 618: `defp integer_value`

```elixir
defp integer_value(value) when is_float(value), do: trunc(value)
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 619: `defp integer_value`

```elixir
defp integer_value(_value), do: 0
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 621: `defp optional_integer`

```elixir
defp optional_integer(value) when is_integer(value), do: value
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 622: `defp optional_integer`

```elixir
defp optional_integer(value) when is_float(value), do: trunc(value)
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 623: `defp optional_integer`

```elixir
defp optional_integer(_value), do: nil
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 625: `defp normalize_positive_integer`

```elixir
defp normalize_positive_integer(value, _fallback) when is_integer(value) and value > 0, do: value
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 628: `defp normalize_positive_integer`

```elixir
defp normalize_positive_integer(_value, fallback), do: fallback
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 630: `defp normalize_non_negative_integer`

```elixir
defp normalize_non_negative_integer(value, _fallback) when is_integer(value) and value >= 0, do: value
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 633: `defp normalize_non_negative_integer`

```elixir
defp normalize_non_negative_integer(_value, fallback), do: max(integer_value(fallback), 0)
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 635: `defp map_value`

```elixir
defp map_value(map, key) when is_map(map), do: Map.get(map, key) || Map.get(map, Atom.to_string(key))
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор stream/job/history записи.

### line 638: `defp map_value`

```elixir
defp map_value(_map, _key), do: nil
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор stream/job/history записи.

### line 640: `defp iso8601_ms`

```elixir
defp iso8601_ms(unix_ms) when is_integer(unix_ms) do
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 646: `defp iso8601_ms`

```elixir
defp iso8601_ms(_unix_ms), do: DateTime.utc_now() |> DateTime.to_iso8601()
```

**Роль.** внутренний helper Streams pipeline.

**Параметры.**

- `_unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
