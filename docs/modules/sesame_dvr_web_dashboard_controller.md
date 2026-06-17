# `SesameDvr.Web.DashboardController`

Отдаёт Dashboard UI assets.

- Исходник: `lib/sesame_dvr/web/dashboard_controller.ex`
- Функций/клауза: 3

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Отдаёт Dashboard UI assets. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 13: `def index`

```elixir
def index(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.

### line 25: `def asset`

```elixir
def asset(conn, filename) do
```

**Роль.** отдаёт HTTP response/static asset/page.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `filename` - путь к static asset, segment, playlist или export файлу.

### line 32: `defp serve_file`

```elixir
defp serve_file(conn, filename, content_type) do
```

**Роль.** внутренний helper web/API controller pipeline.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `filename` - путь к static asset, segment, playlist или export файлу.
- `content_type` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
