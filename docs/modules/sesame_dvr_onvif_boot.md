# `SesameDvr.Onvif.Boot`

Startup ONVIF event subscribers по конфигу.

- Исходник: `lib/sesame_dvr/onvif/boot.ex`
- Функций/клауза: 4

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Startup ONVIF event subscribers по конфигу. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в ONVIF/event pipeline.

## Функции

### line 15: `def start_link`

```elixir
def start_link(_opts) do
```

**Роль.** запускает GenServer/subscriber/cache процесс модуля.

**Параметры.**

- `_opts` - keyword/options map с ONVIF runtime/discovery/event flags.

### line 20: `def init`

```elixir
def init(state) do
```

**Роль.** callback GenServer/OTP lifecycle для ONVIF состояния.

**Параметры.**

- `state` - состояние GenServer/cache/subscriber процесса.

### line 26: `def handle_info`

```elixir
def handle_info(:boot, state) do
```

**Роль.** callback GenServer/OTP lifecycle для ONVIF состояния.

**Параметры.**

- `:boot` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/cache/subscriber процесса.

### line 63: `defp large_process_heap`

```elixir
defp large_process_heap? do
```

**Роль.** внутренний helper ONVIF pipeline.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
