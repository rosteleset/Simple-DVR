# `native/license_anchor/build.rs`

Файл: `native/license_anchor/build.rs`.

Build script protected license anchor crate. Он проверяет protected build env, читает anchor secret из `SESAME_DVR_ANCHOR_SECRET_HEX`/`SESAME_DVR_ANCHOR_SECRET`, генерирует obfuscated secret source в `OUT_DIR` и падает, если protected build собран без секрета.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

### line 5: `main`
Контекст: `free`.

Сигнатура: `fn main()`.

Параметры: `нет`.

Назначение: Cargo build entrypoint: объявляет env dependencies, проверяет protected build secret и генерирует obfuscated secret source.

### line 19: `protected_build`
Контекст: `free`.

Сигнатура: `fn protected_build() -> bool`.

Параметры: `нет`.

Назначение: Читает `SESAME_DVR_ANCHOR_PROTECTED_BUILD` как truthy flag.

### line 29: `anchor_secret_missing`
Контекст: `free`.

Сигнатура: `fn anchor_secret_missing() -> bool`.

Параметры: `нет`.

Назначение: Проверяет, что оба secret env пустые/не заданы.

### line 38: `write_obfuscated_secret`
Контекст: `free`.

Сигнатура: `fn write_obfuscated_secret()`.

Параметры: `нет`.

Назначение: Генерирует `anchor_secret_obfuscated.rs` в `OUT_DIR` с XOR-obfuscated secret и флагом provided.

### line 58: `anchor_secret_bytes`
Контекст: `free`.

Сигнатура: `fn anchor_secret_bytes() -> (Vec<u8>, bool)`.

Параметры: `нет`.

Назначение: Выбирает secret из hex/plain env или development fallback.

### line 74: `xor_key`
Контекст: `free`.

Сигнатура: `fn xor_key(len: usize) -> Vec<u8>`.

Параметры: `len: usize`.

Назначение: Строит deterministic XOR key нужной длины.

### line 80: `hex_decode`
Контекст: `free`.

Сигнатура: `fn hex_decode(value: &str) -> Option<Vec<u8>>`.

Параметры: `value: &str`.

Назначение: Декодирует even-length hex string в bytes.
