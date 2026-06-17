# `SesameDvr.Web.AdminController`

Отдаёт admin UI assets/bootstrap.

- Исходник: `lib/sesame_dvr/web/admin_controller.ex`
- Функций/клауза: 5

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Отдаёт admin UI assets/bootstrap. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 18: `def index`

```elixir
def index(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 22: `def asset`

```elixir
def asset(conn, filename) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `filename` - путь к static asset, segment, playlist или export файлу.

### line 29: `def status_icon`

```elixir
def status_icon(conn, variant, filename) when variant in ["plain", "tile"] do
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `variant` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `filename` - путь к static asset, segment, playlist или export файлу.

### line 37: `def status_icon`

```elixir
def status_icon(conn, _variant, _filename), do: send_resp(conn, 404, "Not found")
```

**Роль.** формирует status/metrics ответ для API/Dashboard.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_variant` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_filename` - путь к static asset, segment, playlist или export файлу.

### line 39: `defp serve_file`

```elixir
defp serve_file(conn, filename, content_type) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `filename` - путь к static asset, segment, playlist или export файлу.
- `content_type` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
