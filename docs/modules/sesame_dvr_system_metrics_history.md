# `SesameDvr.SystemMetricsHistory`

Периодически пишет time-series history для графиков.

- Исходник: `lib/sesame_dvr/system_metrics_history.ex`
- Функций/клауза: 185

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Периодически пишет time-series history для графиков. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в metrics/profiling/debug pipeline.

## Функции

### line 348: `def start_link`

```elixir
def start_link(opts) do
```

**Роль.** запускает GenServer/history/debug процесс.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 352: `def history`

```elixir
def history(range \\ @default_range) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `range` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 358: `def history_json`

```elixir
def history_json(range \\ @default_range, opts \\ []) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `range` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 365: `def history_json_result`

```elixir
def history_json_result(range \\ @default_range, opts \\ []) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `range` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 372: `def record_now`

```elixir
def record_now do
```

**Роль.** публичная функция metrics/profiling/debug модуля.

**Параметры.**

- Нет явных параметров.

### line 378: `def sample_from_snapshot`

```elixir
def sample_from_snapshot(snapshot, previous_sample \\ nil, opts \\ []) when is_map(snapshot) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.
- `previous_sample` - метрический sample/snapshot для history или Dashboard.
- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 1346: `def init`

```elixir
def init(opts) do
```

**Роль.** callback GenServer/OTP lifecycle для metrics/debug состояния.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 1376: `def handle_call`

```elixir
def handle_call({:history, range}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для metrics/debug состояния.

**Параметры.**

- `{:history, range}` - time-series history data.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/history/debug store.

### line 1381: `def handle_call`

```elixir
def handle_call({:history_json, range, opts}, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для metrics/debug состояния.

**Параметры.**

- `{:history_json, range, opts}` - keyword/options map с metrics/profiling/debug flags.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/history/debug store.

### line 1388: `def handle_call`

```elixir
def handle_call(:record_now, _from, state) do
```

**Роль.** callback GenServer/OTP lifecycle для metrics/debug состояния.

**Параметры.**

- `:record_now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_from` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/history/debug store.

### line 1394: `def handle_info`

```elixir
def handle_info(:sample, state) do
```

**Роль.** callback GenServer/OTP lifecycle для metrics/debug состояния.

**Параметры.**

- `:sample` - метрический sample/snapshot для history или Dashboard.
- `state` - состояние GenServer/history/debug store.

### line 1398: `defp schedule_sample`

```elixir
defp schedule_sample(state, delay_ms \\ nil) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `state` - состояние GenServer/history/debug store.
- `delay_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1403: `defp record_sample`

```elixir
defp record_sample(state) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `state` - состояние GenServer/history/debug store.

### line 1448: `defp maybe_put_materialization_lag_stats`

```elixir
defp maybe_put_materialization_lag_stats(snapshot) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.

### line 1476: `defp safe_materializer_stats`

```elixir
defp safe_materializer_stats(module) do
```

**Роль.** снимает или агрегирует runtime metrics snapshot.

**Параметры.**

- `module` - module/category label для классификации profiling.

### line 1484: `defp persist_sample`

```elixir
defp persist_sample(state, sample) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `state` - состояние GenServer/history/debug store.
- `sample` - метрический sample/snapshot для history или Dashboard.

### line 1501: `defp append_sample`

```elixir
defp append_sample(path, sample) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `sample` - метрический sample/snapshot для history или Dashboard.

### line 1514: `defp rewrite_file`

```elixir
defp rewrite_file(state) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `state` - состояние GenServer/history/debug store.

### line 1531: `defp write_file`

```elixir
defp write_file(path, content, modes) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `content` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `modes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1549: `defp raw_write_file`

```elixir
defp raw_write_file(path, content, modes) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `content` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `modes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1557: `defp response`

```elixir
defp response(state, range, opts) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `state` - состояние GenServer/history/debug store.
- `range` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 1587: `defp response_json`

```elixir
defp response_json(state, range, opts) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `state` - состояние GenServer/history/debug store.
- `range` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 1608: `defp history_from_file`

```elixir
defp history_from_file(range, opts) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `range` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 1621: `defp history_unavailable_response`

```elixir
defp history_unavailable_response(range, opts, reason) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `range` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с metrics/profiling/debug flags.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1642: `defp history_selection`

```elixir
defp history_selection(opts) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 1670: `defp history_selection_cache_key`

```elixir
defp history_selection_cache_key(opts) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 1677: `defp history_group_response`

```elixir
defp history_group_response(opts) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 1688: `defp normalize_history_list`

```elixir
defp normalize_history_list(nil), do: []
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1689: `defp normalize_history_list`

```elixir
defp normalize_history_list(""), do: []
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1691: `defp normalize_history_list`

```elixir
defp normalize_history_list(value) when is_binary(value) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1699: `defp normalize_history_list`

```elixir
defp normalize_history_list(value) when is_list(value) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1705: `defp normalize_history_list`

```elixir
defp normalize_history_list(value), do: normalize_history_list(to_string(value))
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1707: `defp history_group_keys`

```elixir
defp history_group_keys("base"), do: MapSet.to_list(@base_history_keys)
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `"base"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1709: `defp history_group_keys`

```elixir
defp history_group_keys("overview") do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `"overview"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1714: `defp history_group_keys`

```elixir
defp history_group_keys("io") do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `"io"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1719: `defp history_group_keys`

```elixir
defp history_group_keys("queues") do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `"queues"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1724: `defp history_group_keys`

```elixir
defp history_group_keys("network") do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `"network"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1728: `defp history_group_keys`

```elixir
defp history_group_keys("cpu") do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `"cpu"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1756: `defp history_group_keys`

```elixir
defp history_group_keys("memory") do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `"memory"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1775: `defp history_group_keys`

```elixir
defp history_group_keys("beam"), do: history_keys_with_prefixes(["beam"])
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `"beam"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1777: `defp history_group_keys`

```elixir
defp history_group_keys("disk") do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `"disk"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1781: `defp history_group_keys`

```elixir
defp history_group_keys("disk_flow") do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `"disk_flow"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1794: `defp history_group_keys`

```elixir
defp history_group_keys("disk_io") do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `"disk_io"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1798: `defp history_group_keys`

```elixir
defp history_group_keys("index_formats") do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `"index_formats"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1802: `defp history_group_keys`

```elixir
defp history_group_keys("delete_queue") do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `"delete_queue"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1806: `defp history_group_keys`

```elixir
defp history_group_keys("write_queue") do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `"write_queue"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1810: `defp history_group_keys`

```elixir
defp history_group_keys("catalog") do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `"catalog"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1814: `defp history_group_keys`

```elixir
defp history_group_keys("materialization_lag") do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `"materialization_lag"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1818: `defp history_group_keys`

```elixir
defp history_group_keys("ingest") do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `"ingest"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1822: `defp history_group_keys`

```elixir
defp history_group_keys("storage") do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `"storage"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1826: `defp history_group_keys`

```elixir
defp history_group_keys("streams") do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `"streams"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1830: `defp history_group_keys`

```elixir
defp history_group_keys(_unknown), do: []
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `_unknown` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1832: `defp history_keys_with_prefixes`

```elixir
defp history_keys_with_prefixes(prefixes) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `prefixes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1836: `defp history_exact_keys`

```elixir
defp history_exact_keys(keys) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `keys` - ключ или идентификатор trace/history/cache записи.

### line 1840: `defp select_history_sample`

```elixir
defp select_history_sample(nil, _selection), do: nil
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_selection` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1841: `defp select_history_sample`

```elixir
defp select_history_sample(sample, nil), do: sample
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `sample` - метрический sample/snapshot для history или Dashboard.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1843: `defp select_history_sample`

```elixir
defp select_history_sample(sample, selection) when is_map(sample) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `sample` - метрический sample/snapshot для history или Dashboard.
- `selection` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1858: `defp history_max_points`

```elixir
defp history_max_points(opts) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `opts` - keyword/options map с metrics/profiling/debug flags.

### line 1864: `defp normalize_history_max_points`

```elixir
defp normalize_history_max_points(nil), do: @default_history_json_max_points
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1865: `defp normalize_history_max_points`

```elixir
defp normalize_history_max_points(false), do: nil
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `false` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1867: `defp normalize_history_max_points`

```elixir
defp normalize_history_max_points(value) when is_integer(value) and value > 0 do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1873: `defp normalize_history_max_points`

```elixir
defp normalize_history_max_points(_value), do: @default_history_json_max_points
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1875: `defp downsample_samples`

```elixir
defp downsample_samples(samples, nil), do: samples
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `samples` - метрический sample/snapshot для history или Dashboard.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1877: `defp downsample_samples`

```elixir
defp downsample_samples(samples, max_points) when is_integer(max_points) and max_points > 0 do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `samples` - метрический sample/snapshot для history или Dashboard.
- `max_points` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1894: `defp bucket_representative_samples`

```elixir
defp bucket_representative_samples([]), do: []
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1895: `defp bucket_representative_samples`

```elixir
defp bucket_representative_samples([sample]), do: [sample]
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `[sample]` - метрический sample/snapshot для history или Dashboard.

### line 1897: `defp bucket_representative_samples`

```elixir
defp bucket_representative_samples(samples) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `samples` - метрический sample/snapshot для history или Dashboard.

### line 1901: `defp max_pressure_sample`

```elixir
defp max_pressure_sample(samples) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `samples` - метрический sample/snapshot для history или Dashboard.

### line 1905: `defp sample_pressure_score`

```elixir
defp sample_pressure_score(sample) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `sample` - метрический sample/snapshot для history или Dashboard.

### line 1944: `defp latest_sample_key`

```elixir
defp latest_sample_key([]), do: nil
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1946: `defp latest_sample_key`

```elixir
defp latest_sample_key(samples), do: samples |> List.first() |> map_value(:unixMs)
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `samples` - метрический sample/snapshot для history или Dashboard.

### line 1948: `defp load_samples`

```elixir
defp load_samples(path, retention_ms) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1959: `defp decode_sample`

```elixir
defp decode_sample(line) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `line` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1966: `defp normalize_sample`

```elixir
defp normalize_sample(map) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1973: `defp ensure_unix_ms`

```elixir
defp ensure_unix_ms(%{unixMs: unix_ms} = sample) when is_number(unix_ms), do: sample
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `sample` - метрический sample/snapshot для history или Dashboard.

### line 1974: `defp ensure_unix_ms`

```elixir
defp ensure_unix_ms(sample), do: Map.put(sample, :unixMs, unix_ms(sample[:collectedAt]))
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `sample` - метрический sample/snapshot для history или Dashboard.

### line 1976: `defp ensure_sample_defaults`

```elixir
defp ensure_sample_defaults(sample) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `sample` - метрический sample/snapshot для history или Dashboard.

### line 2149: `defp normalize_key`

```elixir
defp normalize_key(key) when is_binary(key) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `key` - ключ или идентификатор trace/history/cache записи.

### line 2153: `defp normalize_key`

```elixir
defp normalize_key(key), do: key
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `key` - ключ или идентификатор trace/history/cache записи.

### line 2155: `defp trim_samples`

```elixir
defp trim_samples(samples, retention_ms) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `samples` - метрический sample/snapshot для history или Dashboard.
- `retention_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2160: `defp normalize_range`

```elixir
defp normalize_range(value) when is_binary(value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2165: `defp normalize_range`

```elixir
defp normalize_range(_value), do: normalize_range(@default_range)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2167: `defp cpu_percent`

```elixir
defp cpu_percent(cpu, previous) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `cpu` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2191: `defp cpu_core_to_host_percent`

```elixir
defp cpu_core_to_host_percent(total_cpu_percent, logical_cores) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `total_cpu_percent` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `logical_cores` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2199: `defp beam_cpu_core_percent`

```elixir
defp beam_cpu_core_percent(beam_cpu_time, cpu, previous, logical_cores) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `beam_cpu_time` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cpu` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `logical_cores` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2209: `defp nginx_cpu_core_percent`

```elixir
defp nginx_cpu_core_percent(nginx_cpu_time, cpu, previous, logical_cores) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `nginx_cpu_time` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cpu` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `logical_cores` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2219: `defp process_cpu_core_percent`

```elixir
defp process_cpu_core_percent(current_time, previous_time, current_total, previous_total, cores)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `current_time` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous_time` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `current_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cores` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2230: `defp process_cpu_core_percent`

```elixir
defp process_cpu_core_percent( _current_time, _previous_time, _current_total, _previous_total, _cores ), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_current_time` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_previous_time` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_current_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_previous_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_cores` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2239: `defp native_thread_cpu_core_percent`

```elixir
defp native_thread_cpu_core_percent( current_sample, previous_sample, current_total, previous_total, cores )
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `current_sample` - метрический sample/snapshot для history или Dashboard.
- `previous_sample` - метрический sample/snapshot для history или Dashboard.
- `current_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `cores` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2261: `defp native_thread_cpu_core_percent`

```elixir
defp native_thread_cpu_core_percent( _current_sample, _previous_sample, _current_total, _previous_total, _cores ), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_current_sample` - метрический sample/snapshot для history или Dashboard.
- `_previous_sample` - метрический sample/snapshot для history или Dashboard.
- `_current_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_previous_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_cores` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2270: `defp native_thread_cpu_delta`

```elixir
defp native_thread_cpu_delta(current_sample, previous_sample) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `current_sample` - метрический sample/snapshot для history или Dashboard.
- `previous_sample` - метрический sample/snapshot для history или Dashboard.

### line 2280: `defp native_thread_cpu_delta_by_tid`

```elixir
defp native_thread_cpu_delta_by_tid(current_by_tid, previous_by_tid) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `current_by_tid` - ключ или идентификатор trace/history/cache записи.
- `previous_by_tid` - ключ или идентификатор trace/history/cache записи.

### line 2298: `defp native_thread_cpu_delta_by_sum`

```elixir
defp native_thread_cpu_delta_by_sum(current_sample, previous_sample) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `current_sample` - метрический sample/snapshot для history или Dashboard.
- `previous_sample` - метрический sample/snapshot для history или Dashboard.

### line 2314: `defp previous_ingest_native_thread_cpu_sample`

```elixir
defp previous_ingest_native_thread_cpu_sample(previous_sample) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `previous_sample` - метрический sample/snapshot для history или Dashboard.

### line 2321: `defp service_cpu_percent`

```elixir
defp service_cpu_percent(components) when is_list(components) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `components` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2330: `defp service_other_cpu_percent`

```elixir
defp service_other_cpu_percent(service_cpu_percent, ingest_cpu_percent)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `service_cpu_percent` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `ingest_cpu_percent` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2337: `defp service_other_cpu_percent`

```elixir
defp service_other_cpu_percent(_service_cpu_percent, _ingest_cpu_percent), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_service_cpu_percent` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_ingest_cpu_percent` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2339: `defp service_component_without`

```elixir
defp service_component_without(value, subtract) when is_number(value) and is_number(subtract) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `subtract` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2345: `defp service_component_without`

```elixir
defp service_component_without(value, _subtract), do: value
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_subtract` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2347: `defp sum_cpu_core_percent`

```elixir
defp sum_cpu_core_percent(values) when is_list(values) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `values` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2356: `defp ingest_avg_ms_per_second`

```elixir
defp ingest_avg_ms_per_second(ingest_profile, total_key) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `ingest_profile` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total_key` - ключ или идентификатор trace/history/cache записи.

### line 2360: `defp ingest_avg_per_stream`

```elixir
defp ingest_avg_per_stream(ingest_profile, total_key) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `ingest_profile` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total_key` - ключ или идентификатор trace/history/cache записи.

### line 2369: `defp host_other_cpu_percent`

```elixir
defp host_other_cpu_percent(cpu_percent, components)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `cpu_percent` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `components` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2381: `defp host_other_cpu_percent`

```elixir
defp host_other_cpu_percent(_cpu_percent, _components), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_cpu_percent` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_components` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2383: `defp subtract_bytes`

```elixir
defp subtract_bytes(total, subtract) when is_number(total) and is_number(subtract) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `subtract` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2387: `defp subtract_bytes`

```elixir
defp subtract_bytes(_total, _subtract), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_subtract` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2389: `defp service_memory_fallback`

```elixir
defp service_memory_fallback(value, beam_rss_bytes, beam_runtime_bytes) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `beam_rss_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `beam_runtime_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2398: `defp positive_number`

```elixir
defp positive_number?(value), do: is_number(value) and value > 0
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2400: `defp host_other_memory_bytes`

```elixir
defp host_other_memory_bytes(used_bytes, components)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `used_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `components` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2410: `defp host_other_memory_bytes`

```elixir
defp host_other_memory_bytes(_used_bytes, _components), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_used_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_components` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2412: `defp maybe_put_ingest_profile`

```elixir
defp maybe_put_ingest_profile(snapshot) do
```

**Роль.** классифицирует profiling/reductions/CPU данные.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.

### line 2419: `defp maybe_put_history_ingest_profile`

```elixir
defp maybe_put_history_ingest_profile(snapshot) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.

### line 2426: `defp history_ingest_profile`

```elixir
defp history_ingest_profile do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- Нет явных параметров.

### line 2442: `defp ingest_native_thread_cpu_sample`

```elixir
defp ingest_native_thread_cpu_sample(snapshot) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `snapshot` - метрический sample/snapshot для history или Dashboard.

### line 2463: `defp preview_timelapse_write_rate`

```elixir
defp preview_timelapse_write_rate(disk_flow, previous_sample, unix_ms) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `disk_flow` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous_sample` - метрический sample/snapshot для history или Dashboard.
- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2479: `defp storage_pressure`

```elixir
defp storage_pressure(disks, retention) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `disks` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `retention` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2514: `defp storage_volume_disk`

```elixir
defp storage_volume_disk?(disk) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(disk) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2518: `defp storage_volume_high_usage_threshold`

```elixir
defp storage_volume_high_usage_threshold(disk) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `disk` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2526: `defp storage_volume_full`

```elixir
defp storage_volume_full?(disk) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(disk) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2537: `defp network_rate`

```elixir
defp network_rate(direction, unix_ms, totals, previous) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `direction` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `totals` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2558: `defp counter_rate`

```elixir
defp counter_rate(current, previous, unix_ms, previous_unix_ms)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous_unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2564: `defp counter_rate`

```elixir
defp counter_rate(_current, _previous, _unix_ms, _previous_unix_ms), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_previous_unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2566: `defp number_counter_rate`

```elixir
defp number_counter_rate(current, previous, unix_ms, previous_unix_ms)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous_unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2572: `defp number_counter_rate`

```elixir
defp number_counter_rate(_current, _previous, _unix_ms, _previous_unix_ms), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_previous` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_previous_unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2574: `defp sample_counter_rate`

```elixir
defp sample_counter_rate(current, previous_sample, previous_key, unix_ms) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `current` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous_sample` - метрический sample/snapshot для history или Dashboard.
- `previous_key` - ключ или идентификатор trace/history/cache записи.
- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2583: `defp counter_value`

```elixir
defp counter_value(map, key), do: integer_value(map_value(map, key))
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.

### line 2585: `defp network_totals`

```elixir
defp network_totals(network) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `network` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2603: `defp sum_integer_values`

```elixir
defp sum_integer_values(values) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `values` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2610: `defp beam_cpu_time_jiffies`

```elixir
defp beam_cpu_time_jiffies do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 2614: `defp nginx_cpu_time_jiffies`

```elixir
defp nginx_cpu_time_jiffies do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 2630: `defp cached_nginx_pids`

```elixir
defp cached_nginx_pids do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 2647: `defp refresh_nginx_pid_cache`

```elixir
defp refresh_nginx_pid_cache(now_ms) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `now_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2653: `defp live_pid_list`

```elixir
defp live_pid_list?([]), do: false
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?([])` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2655: `defp live_pid_list`

```elixir
defp live_pid_list?(pids) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(pids) do` - BEAM process/scheduler profiling input.

### line 2659: `defp scan_nginx_pids`

```elixir
defp scan_nginx_pids do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 2668: `defp nginx_pids_from_command`

```elixir
defp nginx_pids_from_command do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 2681: `defp scan_nginx_pids_from_proc_stat`

```elixir
defp scan_nginx_pids_from_proc_stat do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- Нет явных параметров.

### line 2688: `defp nginx_pid`

```elixir
defp nginx_pid?(pid_text) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(pid_text) do` - BEAM process/scheduler profiling input.

### line 2697: `defp nginx_cached_process_cpu_time`

```elixir
defp nginx_cached_process_cpu_time(pid_text) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `pid_text` - BEAM process/scheduler profiling input.

### line 2707: `defp proc_stat_cpu_time`

```elixir
defp proc_stat_cpu_time(path) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2711: `defp proc_stat_sample`

```elixir
defp proc_stat_sample(path) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2727: `defp disk_for_path`

```elixir
defp disk_for_path(disks, path), do: Enum.find(disks, &disk_path?(&1, path))
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `disks` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `path` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2729: `defp disk_path`

```elixir
defp disk_path?(disk, path), do: disk_path(disk) == path
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(disk, path)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2731: `defp disk_path`

```elixir
defp disk_path(nil), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2733: `defp disk_path`

```elixir
defp disk_path(disk), do: map_value(disk, :path) || map_value(disk, :volumeRoot) || map_value(disk, :mount)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `disk` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2736: `defp disk_percent`

```elixir
defp disk_percent(nil), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2738: `defp disk_percent`

```elixir
defp disk_percent(disk), do:
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `disk` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2743: `defp history_disks`

```elixir
defp history_disks(disks) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `disks` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2753: `defp history_disk`

```elixir
defp history_disk(disk) when is_map(disk) do
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `disk` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2773: `defp history_disk`

```elixir
defp history_disk(_disk), do: nil
```

**Роль.** обрабатывает time-series sample/history.

**Параметры.**

- `_disk` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2775: `defp disk_io_lane_number`

```elixir
defp disk_io_lane_number(disk_io, lane_name, key) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `disk_io` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `lane_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.

### line 2783: `defp disk_io_lane_integer`

```elixir
defp disk_io_lane_integer(disk_io, lane_name, key) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `disk_io` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `lane_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.

### line 2791: `defp disk_io_lane_counter_rate`

```elixir
defp disk_io_lane_counter_rate( disk_io, lane_name, lane_key, previous_sample, previous_key, unix_ms ) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `disk_io` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `lane_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `lane_key` - ключ или идентификатор trace/history/cache записи.
- `previous_sample` - метрический sample/snapshot для history или Dashboard.
- `previous_key` - ключ или идентификатор trace/history/cache записи.
- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2808: `defp disk_io_lane_avg_run_ms`

```elixir
defp disk_io_lane_avg_run_ms( disk_io, lane_name, previous_sample, previous_run_key, previous_done_key ) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `disk_io` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `lane_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous_sample` - метрический sample/snapshot для history или Dashboard.
- `previous_run_key` - ключ или идентификатор trace/history/cache записи.
- `previous_done_key` - ключ или идентификатор trace/history/cache записи.

### line 2834: `defp disk_io_delete_rate`

```elixir
defp disk_io_delete_rate(disk_io, key) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `disk_io` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.

### line 2846: `defp index_format_op_count`

```elixir
defp index_format_op_count(stats, op) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `stats` - runtime metrics/statistics map.
- `op` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2853: `defp index_format_op_rate`

```elixir
defp index_format_op_rate(stats, op, previous_sample, previous_key, unix_ms) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `stats` - runtime metrics/statistics map.
- `op` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `previous_sample` - метрический sample/snapshot для history или Dashboard.
- `previous_key` - ключ или идентификатор trace/history/cache записи.
- `unix_ms` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2859: `defp index_format_op_number`

```elixir
defp index_format_op_number(stats, op, key) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `stats` - runtime metrics/statistics map.
- `op` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.

### line 2866: `defp percent`

```elixir
defp percent(used, total) when is_number(used) and is_number(total) and total > 0 do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `used` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2870: `defp percent`

```elixir
defp percent(_used, _total), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_used` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_total` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2872: `defp integer_value`

```elixir
defp integer_value(value) when is_integer(value), do: value
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2873: `defp integer_value`

```elixir
defp integer_value(value) when is_float(value), do: round(value)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2874: `defp integer_value`

```elixir
defp integer_value(_value), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2876: `defp number_value`

```elixir
defp number_value(value) when is_number(value), do: value
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2877: `defp number_value`

```elixir
defp number_value(_value), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2879: `defp sum_numbers`

```elixir
defp sum_numbers(values) when is_list(values) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `values` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2889: `defp map_list`

```elixir
defp map_list(nil, _key), do: []
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор trace/history/cache записи.

### line 2891: `defp map_list`

```elixir
defp map_list(map, key) when is_map(map) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.

### line 2898: `defp map_list`

```elixir
defp map_list(_map, _key), do: []
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор trace/history/cache записи.

### line 2900: `defp ensure_map`

```elixir
defp ensure_map(map) when is_map(map), do: map
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2901: `defp ensure_map`

```elixir
defp ensure_map(_value), do: %{}
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2903: `defp put_if_missing`

```elixir
defp put_if_missing(map, key, value) when is_map(map) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2911: `defp map_value`

```elixir
defp map_value(nil, _key), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор trace/history/cache записи.

### line 2913: `defp map_value`

```elixir
defp map_value(map, key) when is_map(map) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - ключ или идентификатор trace/history/cache записи.

### line 2923: `defp map_value`

```elixir
defp map_value(_map, _key), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - ключ или идентификатор trace/history/cache записи.

### line 2925: `defp get_in_map`

```elixir
defp get_in_map(map, keys) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `keys` - ключ или идентификатор trace/history/cache записи.

### line 2934: `defp unix_ms`

```elixir
defp unix_ms(nil), do: DateTime.utc_now() |> DateTime.to_unix(:millisecond)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2936: `defp unix_ms`

```elixir
defp unix_ms(value) when is_binary(value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2943: `defp unix_ms`

```elixir
defp unix_ms(_value), do: DateTime.utc_now() |> DateTime.to_unix(:millisecond)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2945: `defp parse_int`

```elixir
defp parse_int(value) when is_binary(value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2952: `defp parse_int`

```elixir
defp parse_int(value) when is_integer(value), do: value
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2953: `defp parse_int`

```elixir
defp parse_int(_value), do: nil
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2955: `defp numeric_text`

```elixir
defp numeric_text?(value) when is_binary(value) do
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2962: `defp numeric_text`

```elixir
defp numeric_text?(_value), do: false
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `?(_value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2964: `defp clamp`

```elixir
defp clamp(value, min, max), do: value |> Kernel.max(min) |> Kernel.min(max)
```

**Роль.** внутренний helper metrics/profiling/debug pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `min` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `max` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
