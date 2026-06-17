# `SesameDvr.LogRedactor`

Файл: `lib/sesame_dvr/log_redactor.ex`

Маскирует credentials в URL и произвольных log-строках перед выводом в runtime
логи и диагностические структуры.

## Публичные функции

### `redact_url(url)`

Параметры:

- `url` - строковый URL или произвольное значение.

Если `url` является binary и парсится как URL с `scheme`, `host` и
`userinfo`, возвращает URL с `userinfo: "<redacted>"`. Неподходящие строки
возвращаются без изменений. Не-binary значения возвращаются без изменений.

### `redact_text(text)`

Параметры:

- `text` - строка с произвольным текстом или произвольное значение.

Для binary-строки заменяет userinfo в найденных URL-подстроках на
`<redacted>`. Поиск делается regexp-ом по схеме URL и userinfo до `@`.
Не-binary значения возвращаются без изменений.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.
