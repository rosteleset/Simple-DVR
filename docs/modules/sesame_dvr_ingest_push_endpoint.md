# `SesameDvr.Ingest.PushEndpoint`

Построение push/pull endpoint URL для RTMP/SRT ingest.

- Исходник: `lib/sesame_dvr/ingest/push_endpoint.ex`
- Функций/клауза: 23

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Построение push/pull endpoint URL для RTMP/SRT ingest. Документ фиксирует каждую `def`/`defp`/`defmacro` клаузу, её параметры и роль в текущем пайплайне.

## Функции

### line 9: `def publish_url`

```elixir
def publish_url(stream_name, token, opts \\ []) when is_binary(stream_name) and is_binary(token) and is_list(opts) do
```

**Роль.** строит URL публикации для внешнего publisher.

**Параметры.**

- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `token` - token, используемый для авторизации publish/pull session.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 17: `def pull_url`

```elixir
def pull_url(stream_name, opts \\ []) when is_binary(stream_name) and is_list(opts) do
```

**Роль.** строит URL локального pull/consumer endpoint.

**Параметры.**

- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 24: `def publish_root_url`

```elixir
def publish_root_url(base_url \\ nil) do
```

**Роль.** возвращает базовый publish root.

**Параметры.**

- `base_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `base_url \\ nil`.

### line 34: `def pull_root_url`

```elixir
def pull_root_url(base_url \\ nil) do
```

**Роль.** возвращает базовый pull root.

**Параметры.**

- `base_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `base_url \\ nil`.

### line 44: `defp configured_publish_root_url`

```elixir
defp configured_publish_root_url do
```

**Роль.** читает и нормализует runtime/env конфигурацию.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 58: `defp configured_pull_root_url`

```elixir
defp configured_pull_root_url do
```

**Роль.** читает и нормализует runtime/env конфигурацию.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 72: `defp normalize_root_url`

```elixir
defp normalize_root_url(value) when is_binary(value) do
```

**Роль.** нормализует входное значение к внутреннему представлению.

**Параметры.**

- `value` - входное значение, которое нормализуется или проверяется.

### line 82: `defp base_url_to_rtmp_root`

```elixir
defp base_url_to_rtmp_root(base_url) when is_binary(base_url) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `base_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `base_url`.

### line 91: `defp base_url_to_rtmp_root`

```elixir
defp base_url_to_rtmp_root(_base_url), do: default_publish_root_url()
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `base_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_base_url`.

### line 93: `defp default_publish_root_url`

```elixir
defp default_publish_root_url do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 97: `defp transport`

```elixir
defp transport(opts) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 109: `defp srt_caller_url`

```elixir
defp srt_caller_url(stream_name, opts) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 127: `defp srt_pull_url`

```elixir
defp srt_pull_url(stream_name, _opts) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `stream_name` - имя камеры/потока или ключ, по которому шардируется/фильтруется операция.
- `opts` - keyword/options map, задающий поведение операции или runtime настройки.

### line 137: `defp maybe_add_srt_passphrase`

```elixir
defp maybe_add_srt_passphrase(query) do
```

**Роль.** условно выполняет шаг пайплайна в зависимости от состояния/настроек.

**Параметры.**

- `query` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `query`.

### line 148: `defp configured_srt_publish_host`

```elixir
defp configured_srt_publish_host do
```

**Роль.** читает и нормализует runtime/env конфигурацию.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 155: `defp configured_srt_passphrase`

```elixir
defp configured_srt_passphrase do
```

**Роль.** читает и нормализует runtime/env конфигурацию.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 162: `defp configured_srt_base_port`

```elixir
defp configured_srt_base_port do
```

**Роль.** читает и нормализует runtime/env конфигурацию.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 172: `defp srt_latency_ms`

```elixir
defp srt_latency_ms do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 183: `defp configured_srt_pbkeylen`

```elixir
defp configured_srt_pbkeylen do
```

**Роль.** читает и нормализует runtime/env конфигурацию.

**Параметры.**

- `do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `do`.

### line 197: `defp configured_string`

```elixir
defp configured_string(values) do
```

**Роль.** читает и нормализует runtime/env конфигурацию.

**Параметры.**

- `values` - входное значение, которое нормализуется или проверяется.

### line 212: `defp configured_integer`

```elixir
defp configured_integer(values, default) do
```

**Роль.** читает и нормализует runtime/env конфигурацию.

**Параметры.**

- `values` - входное значение, которое нормализуется или проверяется.
- `default` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `default`.

### line 228: `defp host_from_base_url`

```elixir
defp host_from_base_url(base_url) when is_binary(base_url) do
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `base_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `base_url`.

### line 237: `defp host_from_base_url`

```elixir
defp host_from_base_url(_base_url), do: nil
```

**Роль.** внутренний helper модуля для обработки частного шага пайплайна.

**Параметры.**

- `base_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре `_base_url`.
