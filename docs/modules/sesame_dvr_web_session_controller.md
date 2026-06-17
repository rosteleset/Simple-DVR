# `SesameDvr.Web.SessionController`

Playback session lifecycle API для HLS/WebRTC accounting.

- Исходник: `lib/sesame_dvr/web/session_controller.ex`
- Функций/клауза: 1

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Playback session lifecycle API для HLS/WebRTC accounting. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 10: `def index`

```elixir
def index(conn) do
```

**Роль.** публичная функция web/API модуля.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
