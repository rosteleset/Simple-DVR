# `SesameDvr.CanonicalJSON`

Файл: `lib/sesame_dvr/canonical_json.ex`

Канонический JSON encoder для payload-ов, где важна стабильная сериализация:
ключи map сортируются лексикографически, списки сохраняют порядок, scalar
значения кодируются через `Jason`.

## Публичные функции

### `encode!(value)`

Параметры:

- `value` - map, list, string, number, boolean или `nil`.

Возвращает binary JSON. Для map гарантирует стабильный порядок ключей через
`encode_value/1` и `IO.iodata_to_binary/1`.

## Внутренние функции

### `encode_value(map)`

Параметры:

- `map` - map со строковыми, atom или другими ключами.

Преобразует ключи через `to_string/1`, сортирует их по строковому имени и
кодирует пары как JSON object.

### `encode_value(list)`

Параметры:

- `list` - список JSON-совместимых значений.

Кодирует каждый элемент через `encode_value/1` и собирает JSON array, сохраняя
порядок элементов.

### `encode_value(value)`

Параметры:

- `value` - binary, number, boolean или `nil`.

Кодирует scalar значение через `Jason.encode_to_iodata!/1`.

### `join(entries, separator)`

Параметры:

- `entries` - список iodata-фрагментов.
- `separator` - separator byte/iodata, вставляемый между элементами.

Возвращает iodata с separator между элементами. Для пустого списка возвращает
`[]`, для одного элемента возвращает его без separator.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
