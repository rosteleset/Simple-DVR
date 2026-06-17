# `SesameDvr.RuntimeEnv`

Файл: `lib/sesame_dvr/runtime_env.ex`

Тонкая оболочка над `Application` env и одноимёнными `SESAME_DVR_*`
environment variables. Используется runtime tuning и подсистемами, которым
нужны typed-настройки с дефолтами и нижними границами.

## Публичные функции

### `env_name(key)`

Параметры:

- `key` - atom application env ключа.

Возвращает имя environment variable для ключа: `SESAME_DVR_` + uppercase atom.
Например, `:storage_cache_ttl_ms` превращается в
`SESAME_DVR_STORAGE_CACHE_TTL_MS`.

### `app_env_int(key, default, min \\ 0)`

Параметры:

- `key` - atom ключа в `:sesame_dvr` application env.
- `default` - значение по умолчанию, если настройка отсутствует или невалидна.
- `min` - минимальное допустимое значение, по умолчанию `0`.

Читает значение через `app_or_system_env/2` и нормализует его в integer не ниже
`min`.

### `app_env_number(key, default, min \\ 0)`

Параметры:

- `key` - atom ключа в `:sesame_dvr` application env.
- `default` - значение по умолчанию.
- `min` - минимальное допустимое значение, по умолчанию `0`.

Читает значение через `app_or_system_env/2` и нормализует его в число float не
ниже `min`.

### `app_env_bool(key, default)`

Параметры:

- `key` - atom ключа в `:sesame_dvr` application env.
- `default` - boolean значение по умолчанию.

Читает значение через `app_or_system_env/2` и нормализует его в boolean.

### `app_or_system_env(key, default)`

Параметры:

- `key` - atom ключа в `:sesame_dvr` application env.
- `default` - значение по умолчанию.

Сначала читает `Application.fetch_env(:sesame_dvr, key)`. Если ключа нет,
читает `System.get_env(env_name(key))`. Пустая или отсутствующая env-переменная
заменяется на `default`.

## Внутренние функции

### `normalize_int(value, default, min)`

Параметры:

- `value` - integer, binary или любое другое значение.
- `default` - fallback integer.
- `min` - нижняя граница.

Integer возвращается как `max(value, min)`. Binary парсится через
`Integer.parse/1`; при ошибке возвращается `max(default, min)`.

### `normalize_number(value, default, min)`

Параметры:

- `value` - integer, float, binary или любое другое значение.
- `default` - fallback number.
- `min` - нижняя граница.

Возвращает float-like число не ниже `min`. Binary парсится через
`Float.parse/1`; при ошибке используется `default`.

### `normalize_bool(value, default)`

Параметры:

- `value` - boolean, binary или любое другое значение.
- `default` - fallback boolean.

Boolean возвращается без изменений. Binary распознаёт `1`, `true`, `yes`,
`on` как `true`; `0`, `false`, `no`, `off` как `false`. Неизвестные значения
заменяются на `default`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
