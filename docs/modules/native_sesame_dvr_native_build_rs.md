# `native/sesame_dvr_native/build.rs`

Файл: `native/sesame_dvr_native/build.rs`.

Build script основного NIF crate. Он ищет `libavcodec/bsf.h`, определяет layout `AVBSFContext` и выставляет Cargo cfg `libavcodec_bsf_has_internal`, чтобы `lib.rs` безопасно выбрал ABI FFmpeg bitstream filter.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

### line 5: `main`
Контекст: `free`.

Сигнатура: `fn main()`.

Параметры: `нет`.

Назначение: Cargo build entrypoint: регистрирует cfg key, находит FFmpeg bsf header и включает ABI cfg при наличии поля `internal`.

### line 22: `find_bsf_header`
Контекст: `free`.

Сигнатура: `fn find_bsf_header() -> Option<PathBuf>`.

Параметры: `нет`.

Назначение: Ищет `libavcodec/bsf.h` через pkg-config и стандартные include directories.

### line 51: `push_unique`
Контекст: `free`.

Сигнатура: `fn push_unique(paths: &mut Vec<PathBuf>, seen: &mut HashSet<PathBuf>, path: PathBuf)`.

Параметры: `paths: &mut Vec<PathBuf>, seen: &mut HashSet<PathBuf>, path: PathBuf`.

Назначение: Добавляет include path в список без дублей.

### line 57: `pkg_config_include_dirs`
Контекст: `free`.

Сигнатура: `fn pkg_config_include_dirs(arg: &str) -> Vec<PathBuf>`.

Параметры: `arg: &str`.

Назначение: Читает include directories из `pkg-config libavcodec` для заданного аргумента.

### line 78: `has_bsf_internal_field`
Контекст: `free`.

Сигнатура: `fn has_bsf_internal_field(header: &str) -> bool`.

Параметры: `header: &str`.

Назначение: Проверяет текст header на наличие `AVBSFInternal *internal` поля.
