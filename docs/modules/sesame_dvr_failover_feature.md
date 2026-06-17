# `SesameDvr.Failover.Feature`

License/config gate failover features.

- Исходник: `lib/sesame_dvr/failover/feature.ex`
- Функций/клауза: 3

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

License/config gate failover features. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в failover/backup/repair pipeline.

## Функции

### line 8: `def name`

```elixir
def name, do: @name
```

**Роль.** публичная функция failover модуля.

**Параметры.**

- Нет явных параметров.

### line 10: `def require_enabled`

```elixir
def require_enabled do
```

**Роль.** проверяет feature gate/config доступность failover.

**Параметры.**

- Нет явных параметров.

### line 14: `def enabled`

```elixir
def enabled? do
```

**Роль.** проверяет feature gate/config доступность failover.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
