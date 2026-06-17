# `SesameDvr.Storage.IndexWriteBudget`

Файл: `lib/sesame_dvr/storage/index_write_budget.ex`.

`IndexWriteBudget` - маленький helper для ограничения суммарного объёма index
write в рамках одной операции. Он хранит max bytes и atomic counter на
`:counters`, позволяет стадиям materialization/repair перед записью "списать"
bytes и вернуть явную ошибку, если операция превысила бюджет.

## Публичный API

### `new`

Параметры: `max_bytes`.

Если `max_bytes` - положительное integer значение, создаёт budget map
`%{max_bytes, counter}`. Для любого другого значения возвращает `nil`, что
означает отключённый budget.

### `written_bytes`

Параметры: `budget`.

Возвращает текущее число списанных bytes из budget counter. Для `nil` или
невалидного budget возвращает `0`.

### `charge`

Параметры: `opts`, `phase`, `bytes`.

Берёт `:index_write_budget` из keyword opts и вызывает internal списание bytes.
Если opts не keyword или bytes не неотрицательное integer значение, возвращает
`:ok`.

## Internal helpers

### `charge_budget`

Параметры: `budget`, `phase`, `bytes`.

Проверяет, уложится ли `written_bytes + bytes` в `max_bytes`. Если да -
увеличивает counter и возвращает `:ok`; если нет - возвращает
`{:error, {:budget_exhausted, details}}`, где details содержит phase,
текущие/новые/max bytes.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
