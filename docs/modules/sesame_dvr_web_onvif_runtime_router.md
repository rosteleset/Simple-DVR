# `SesameDvr.Web.OnvifRuntimeRouter`

Мини-router для ONVIF-only runtime role.

- Исходник: `lib/sesame_dvr/web/onvif_runtime_router.ex`
- Функций/клауза: 2

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Мини-router для ONVIF-only runtime role. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в web/API/player pipeline.

## Функции

### line 47: `defp maybe_authorize_onvif_license`

```elixir
defp maybe_authorize_onvif_license(%Plug.Conn{path_info: ["api", "onvif" | _]} = conn, _opts) do
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_opts` - keyword/options map с web/API/playback flags.

### line 59: `defp maybe_authorize_onvif_license`

```elixir
defp maybe_authorize_onvif_license(conn, _opts), do: conn
```

**Роль.** проверяет или формирует auth/token/password данные.

**Параметры.**

- `conn` - Plug.Conn request/response, который читает или изменяет controller.
- `_opts` - keyword/options map с web/API/playback flags.
