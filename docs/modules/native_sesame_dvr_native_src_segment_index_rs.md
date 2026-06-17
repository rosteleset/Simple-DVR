# `native/sesame_dvr_native/src/segment_index.rs`

Файл: `native/sesame_dvr_native/src/segment_index.rs`.

Native SegmentIndex модуль ускоряет операции вокруг archive fMP4 segment metadata: scanning hour directories, parsing relative segment paths, validating MP4 boxes, compact in-memory resource state, range merging, duration inference и Elixir term encode/decode для `SesameDvr.Native.SegmentIndex`.

## Сводка по группам

- `NIF entrypoints`: 22 функций.
- `other helpers`: 11 функций.
- `ranges/durations`: 15 функций.
- `resource state`: 8 функций.
- `scan/path/parse`: 15 функций.
- `term codec`: 10 функций.
- `tests`: 6 функций.
- Всего: 87 функций.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

### line 100: `SegmentIndexResourceState::new`
Контекст: `SegmentIndexResourceState`.

Сигнатура: `fn new( camera_name: String, dvr_root: String, segment_duration: f64, entries: Vec<SegmentEntry>, ) -> Self`.

Параметры: `camera_name: String, dvr_root: String, segment_duration: f64, entries: Vec<SegmentEntry>,`.

Назначение: Resource-state helper: управляет compact in-memory представлением segment index, interned relative paths и cached ranges.

### line 126: `SegmentIndexResourceState::push_entries`
Контекст: `SegmentIndexResourceState`.

Сигнатура: `fn push_entries(&mut self, entries: Vec<SegmentEntry>)`.

Параметры: `&mut self, entries: Vec<SegmentEntry>`.

Назначение: Resource-state helper: управляет compact in-memory представлением segment index, interned relative paths и cached ranges.

### line 132: `SegmentIndexResourceState::push_entry`
Контекст: `SegmentIndexResourceState`.

Сигнатура: `fn push_entry(&mut self, entry: SegmentEntry)`.

Параметры: `&mut self, entry: SegmentEntry`.

Назначение: Resource-state helper: управляет compact in-memory представлением segment index, interned relative paths и cached ranges.

### line 148: `SegmentIndexResourceState::intern_relative`
Контекст: `SegmentIndexResourceState`.

Сигнатура: `fn intern_relative(&mut self, relative: String) -> u32`.

Параметры: `&mut self, relative: String`.

Назначение: Resource-state helper: управляет compact in-memory представлением segment index, interned relative paths и cached ranges.

### line 159: `SegmentIndexResourceState::segment_entry`
Контекст: `SegmentIndexResourceState`.

Сигнатура: `fn segment_entry(&self, entry: &CompactSegmentEntry) -> Option<SegmentEntry>`.

Параметры: `&self, entry: &CompactSegmentEntry`.

Назначение: Resource-state helper: управляет compact in-memory представлением segment index, interned relative paths и cached ranges.

### line 175: `SegmentIndexResourceState::segment_entries`
Контекст: `SegmentIndexResourceState`.

Сигнатура: `fn segment_entries<'a>( &'a self, entries: impl IntoIterator<Item = &'a CompactSegmentEntry>, ) -> Vec<SegmentEntry>`.

Параметры: `&'a self, entries: impl IntoIterator<Item = &'a CompactSegmentEntry>,`.

Назначение: Resource-state helper: управляет compact in-memory представлением segment index, interned relative paths и cached ranges.

### line 186: `resource_from_state`
Контекст: `free`.

Сигнатура: `fn resource_from_state(state: SegmentIndexResourceState) -> ResourceArc<SegmentIndexResource>`.

Параметры: `state: SegmentIndexResourceState`.

Назначение: Resource-state helper: управляет compact in-memory представлением segment index, interned relative paths и cached ranges.

### line 200: `register_resources`
Контекст: `free`.

Сигнатура: `pub fn register_resources(env: Env)`.

Параметры: `env: Env`.

Назначение: Регистрирует Rustler resource type для `SegmentIndexResource` при загрузке NIF.

### line 205: `nif_segment_index_scan_hour`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_scan_hour<'a>( env: Env<'a>, camera_path: String, hour_key: String, hour_path: String, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, camera_path: String, hour_key: String, hour_path: String,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 220: `nif_segment_index_entry_from_path`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_entry_from_path<'a>( env: Env<'a>, camera_path: String, full_path: String, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, camera_path: String, full_path: String,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 236: `nif_segment_index_core_entry_from_path`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_core_entry_from_path<'a>( env: Env<'a>, camera_path: String, full_path: String, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, camera_path: String, full_path: String,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 248: `nif_segment_index_core_entry_from_relative`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_core_entry_from_relative<'a>( env: Env<'a>, relative: String, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, relative: String,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 259: `nif_segment_index_core_parse_segment_filename`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_core_parse_segment_filename<'a>( env: Env<'a>, filename: String, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, filename: String,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 270: `nif_segment_index_ranges_from_entries`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_ranges_from_entries<'a>( env: Env<'a>, entries: Vec<Term<'a>>, segment_duration: f64, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, entries: Vec<Term<'a>>, segment_duration: f64,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 283: `nif_segment_index_core_ranges_from_entries`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_core_ranges_from_entries<'a>( env: Env<'a>, entries: Vec<Term<'a>>, segment_duration: f64, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, entries: Vec<Term<'a>>, segment_duration: f64,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 292: `nif_segment_index_infer_entry_durations`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_infer_entry_durations<'a>( env: Env<'a>, entries: Vec<Term<'a>>, segment_duration: f64, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, entries: Vec<Term<'a>>, segment_duration: f64,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 305: `nif_segment_index_core_infer_entry_durations`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_core_infer_entry_durations<'a>( env: Env<'a>, entries: Vec<Term<'a>>, segment_duration: f64, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, entries: Vec<Term<'a>>, segment_duration: f64,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 314: `nif_segment_index_resource_new`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_resource_new<'a>( env: Env<'a>, camera_name: String, dvr_root: String, segment_duration: f64, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, camera_name: String, dvr_root: String, segment_duration: f64,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 331: `nif_segment_index_resource_from_entries`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_resource_from_entries<'a>( env: Env<'a>, camera_name: String, dvr_root: String, segment_duration: f64, entries: Vec<Term<'a>>, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, camera_name: String, dvr_root: String, segment_duration: f64, entries: Vec<Term<'a>>,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 353: `nif_segment_index_resource_apply_relative_paths`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_resource_apply_relative_paths<'a>( env: Env<'a>, resource: ResourceArc<SegmentIndexResource>, relative_paths: Vec<String>, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, resource: ResourceArc<SegmentIndexResource>, relative_paths: Vec<String>,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 375: `nif_segment_index_resource_apply_entries`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_resource_apply_entries<'a>( env: Env<'a>, resource: ResourceArc<SegmentIndexResource>, entries: Vec<Term<'a>>, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, resource: ResourceArc<SegmentIndexResource>, entries: Vec<Term<'a>>,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 402: `nif_segment_index_resource_replace_hour`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_resource_replace_hour<'a>( env: Env<'a>, resource: ResourceArc<SegmentIndexResource>, hour_key: String, relative_paths: Vec<String>, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, resource: ResourceArc<SegmentIndexResource>, hour_key: String, relative_paths: Vec<String>,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 427: `nif_segment_index_resource_replace_hour_entries`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_resource_replace_hour_entries<'a>( env: Env<'a>, resource: ResourceArc<SegmentIndexResource>, hour_key: String, entries: Vec<Term<'a>>, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, resource: ResourceArc<SegmentIndexResource>, hour_key: String, entries: Vec<Term<'a>>,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 455: `nif_segment_index_resource_live_entries`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_resource_live_entries<'a>( env: Env<'a>, resource: ResourceArc<SegmentIndexResource>, window: usize, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, resource: ResourceArc<SegmentIndexResource>, window: usize,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 474: `nif_segment_index_resource_live_playlist`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_resource_live_playlist<'a>( env: Env<'a>, resource: ResourceArc<SegmentIndexResource>, camera_name: String, init_ranges: Vec<Term<'a>>, window: usize, segment_duration: f64, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, resource: ResourceArc<SegmentIndexResource>, camera_name: String, init_ranges: Vec<Term<'a>>, window: usize, segment_duration: f64,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 511: `nif_segment_index_resource_entries_in_range`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_resource_entries_in_range<'a>( env: Env<'a>, resource: ResourceArc<SegmentIndexResource>, from_unix: i64, to_unix: i64, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, resource: ResourceArc<SegmentIndexResource>, from_unix: i64, to_unix: i64,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 529: `nif_segment_index_resource_archive_playlist`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_resource_archive_playlist<'a>( env: Env<'a>, resource: ResourceArc<SegmentIndexResource>, camera_name: String, init_ranges: Vec<Term<'a>>, from_unix: i64, to_unix: i64, segment_duration: f64, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, resource: ResourceArc<SegmentIndexResource>, camera_name: String, init_ranges: Vec<Term<'a>>, from_unix: i64, to_unix: i64, segment_duration: f64,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 566: `nif_segment_index_resource_ranges`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_resource_ranges<'a>( env: Env<'a>, resource: ResourceArc<SegmentIndexResource>, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, resource: ResourceArc<SegmentIndexResource>,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 579: `nif_segment_index_resource_latest`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_resource_latest<'a>( env: Env<'a>, resource: ResourceArc<SegmentIndexResource>, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, resource: ResourceArc<SegmentIndexResource>,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 599: `nif_segment_index_resource_snapshot`
Контекст: `free`.

Сигнатура: `fn nif_segment_index_resource_snapshot<'a>( env: Env<'a>, resource: ResourceArc<SegmentIndexResource>, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, resource: ResourceArc<SegmentIndexResource>,`.

Назначение: Rustler NIF entrypoint для Elixir facade `SesameDvr.Native.SegmentIndex`; декодирует terms/resource, вызывает native helper и кодирует результат.

### line 629: `ranges_from_entry_terms`
Контекст: `free`.

Сигнатура: `fn ranges_from_entry_terms<'a>( env: Env<'a>, entries: Vec<Term<'a>>, segment_duration: f64, use_anchor_boundary: bool, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, entries: Vec<Term<'a>>, segment_duration: f64, use_anchor_boundary: bool,`.

Назначение: Range/duration helper: сортирует entries, строит merged ranges и восстанавливает durations с учетом configured segment duration и license anchor.

### line 660: `inferred_entry_durations_term`
Контекст: `free`.

Сигнатура: `fn inferred_entry_durations_term<'a>( env: Env<'a>, entries: Vec<Term<'a>>, segment_duration: f64, use_anchor_boundary: bool, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, entries: Vec<Term<'a>>, segment_duration: f64, use_anchor_boundary: bool,`.

Назначение: Range/duration helper: сортирует entries, строит merged ranges и восстанавливает durations с учетом configured segment duration и license anchor.

### line 686: `segment_index_license_error`
Контекст: `free`.

Сигнатура: `fn segment_index_license_error<'a>(env: Env<'a>) -> Option<Term<'a>>`.

Параметры: `env: Env<'a>`.

Назначение: License/anchor helper: применяет protected license gate или duration anchor к native range calculations.

### line 693: `finalize_ranges_with_anchor`
Контекст: `free`.

Сигнатура: `fn finalize_ranges_with_anchor( ranges: &mut [SegmentRange], ) -> Result<(), license_guard::NativeLicenseError>`.

Параметры: `ranges: &mut [SegmentRange],`.

Назначение: License/anchor helper: применяет protected license gate или duration anchor к native range calculations.

### line 724: `range_end_unix_us`
Контекст: `free`.

Сигнатура: `fn range_end_unix_us(range: &SegmentRange) -> Result<i64, license_guard::NativeLicenseError>`.

Параметры: `range: &SegmentRange`.

Назначение: License/anchor helper: применяет protected license gate или duration anchor к native range calculations.

### line 748: `ok_tuple`
Контекст: `free`.

Сигнатура: `fn ok_tuple<'a>(env: Env<'a>, value: Term<'a>) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, value: Term<'a>`.

Назначение: Term encode helper: кодирует Rust entries/ranges/status в Elixir-compatible return terms.

### line 756: `build_resource_playlist`
Контекст: `free`.

Сигнатура: `fn build_resource_playlist( _state: &SegmentIndexResourceState, _entries: &[CompactSegmentEntry], _camera_name: &str, _init_ranges: &[InitRange], _mode: &str, _segment_duration: f64, _media_sequence: i64, ) -> Result<String, ResourcePlaylistError>`.

Параметры: `_state: &SegmentIndexResourceState, _entries: &[CompactSegmentEntry], _camera_name: &str, _init_ranges: &[InitRange], _mode: &str, _segment_duration: f64, _media_sequence: i64,`.

Назначение: Playlist resource helper: подготавливает archive/live playlist slices из compact resource state.

### line 768: `decode_init_ranges`
Контекст: `free`.

Сигнатура: `fn decode_init_ranges(_init_ranges: Vec<Term>) -> NifResult<Vec<InitRange>>`.

Параметры: `_init_ranges: Vec<Term>`.

Назначение: Playlist resource helper: подготавливает archive/live playlist slices из compact resource state.

### line 772: `scan_hour_entries`
Контекст: `free`.

Сигнатура: `fn scan_hour_entries(_camera_path: &str, hour_key: &str, hour_path: &Path) -> Vec<SegmentEntry>`.

Параметры: `_camera_path: &str, hour_key: &str, hour_path: &Path`.

Назначение: Filesystem/path parser helper: находит segment files или извлекает metadata из archive fMP4 path/filename без Elixir-level обхода.

### line 808: `entry_from_path`
Контекст: `free`.

Сигнатура: `fn entry_from_path(camera_path: &Path, full_path: &Path) -> Option<SegmentEntry>`.

Параметры: `camera_path: &Path, full_path: &Path`.

Назначение: Filesystem/path parser helper: находит segment files или извлекает metadata из archive fMP4 path/filename без Elixir-level обхода.

### line 826: `absolute_path`
Контекст: `free`.

Сигнатура: `fn absolute_path(path: &Path) -> PathBuf`.

Параметры: `path: &Path`.

Назначение: Filesystem/path parser helper: находит segment files или извлекает metadata из archive fMP4 path/filename без Elixir-level обхода.

### line 836: `parse_relative_entry`
Контекст: `free`.

Сигнатура: `fn parse_relative_entry(relative: &str, full_path: Option<&Path>) -> Option<SegmentEntry>`.

Параметры: `relative: &str, full_path: Option<&Path>`.

Назначение: Filesystem/path parser helper: находит segment files или извлекает metadata из archive fMP4 path/filename без Elixir-level обхода.

### line 847: `archive_fmp4_entry`
Контекст: `free`.

Сигнатура: `fn archive_fmp4_entry( relative: &str, year: &str, month: &str, day: &str, hour_name: &str, filename: &str, _full_path: Option<&Path>, ) -> Option<SegmentEntry>`.

Параметры: `relative: &str, year: &str, month: &str, day: &str, hour_name: &str, filename: &str, _full_path: Option<&Path>,`.

Назначение: Filesystem/path parser helper: находит segment files или извлекает metadata из archive fMP4 path/filename без Elixir-level обхода.

### line 884: `archive_entry_valid`
Контекст: `free`.

Сигнатура: `fn archive_entry_valid(entry: &SegmentEntry, full_path: Option<&Path>) -> bool`.

Параметры: `entry: &SegmentEntry, full_path: Option<&Path>`.

Назначение: Filesystem/path parser helper: находит segment files или извлекает metadata из archive fMP4 path/filename без Elixir-level обхода.

### line 890: `hour_dir`
Контекст: `free`.

Сигнатура: `fn hour_dir(value: &str) -> bool`.

Параметры: `value: &str`.

Назначение: Filesystem/path parser helper: находит segment files или извлекает metadata из archive fMP4 path/filename без Elixir-level обхода.

### line 894: `year_dir`
Контекст: `free`.

Сигнатура: `fn year_dir(value: &str) -> bool`.

Параметры: `value: &str`.

Назначение: Filesystem/path parser helper: находит segment files или извлекает metadata из archive fMP4 path/filename без Elixir-level обхода.

### line 898: `month_day_dir`
Контекст: `free`.

Сигнатура: `fn month_day_dir(value: &str) -> bool`.

Параметры: `value: &str`.

Назначение: Filesystem/path parser helper: находит segment files или извлекает metadata из archive fMP4 path/filename без Elixir-level обхода.

### line 902: `parse_segment_filename`
Контекст: `free`.

Сигнатура: `fn parse_segment_filename(filename: &str) -> Option<i64>`.

Параметры: `filename: &str`.

Назначение: Filesystem/path parser helper: находит segment files или извлекает metadata из archive fMP4 path/filename без Elixir-level обхода.

### line 906: `archive_fmp4_unix_ms`
Контекст: `free`.

Сигнатура: `fn archive_fmp4_unix_ms(filename: &str) -> Option<i64>`.

Параметры: `filename: &str`.

Назначение: Filesystem/path parser helper: находит segment files или извлекает metadata из archive fMP4 path/filename без Elixir-level обхода.

### line 916: `parse_i32_exact`
Контекст: `free`.

Сигнатура: `fn parse_i32_exact(value: &str) -> Option<i32>`.

Параметры: `value: &str`.

Назначение: Filesystem/path parser helper: находит segment files или извлекает metadata из archive fMP4 path/filename без Elixir-level обхода.

### line 920: `valid_date`
Контекст: `free`.

Сигнатура: `fn valid_date(year: i32, month: i32, day: i32) -> bool`.

Параметры: `year: i32, month: i32, day: i32`.

Назначение: Filesystem/path parser helper: находит segment files или извлекает metadata из archive fMP4 path/filename без Elixir-level обхода.

### line 928: `days_in_month`
Контекст: `free`.

Сигнатура: `fn days_in_month(year: i32, month: i32) -> i32`.

Параметры: `year: i32, month: i32`.

Назначение: Filesystem/path parser helper: находит segment files или извлекает metadata из archive fMP4 path/filename без Elixir-level обхода.

### line 938: `leap_year`
Контекст: `free`.

Сигнатура: `fn leap_year(year: i32) -> bool`.

Параметры: `year: i32`.

Назначение: Filesystem/path parser helper: находит segment files или извлекает metadata из archive fMP4 path/filename без Elixir-level обхода.

### line 942: `validate_archive_mp4`
Контекст: `free`.

Сигнатура: `fn validate_archive_mp4(path: &Path) -> bool`.

Параметры: `path: &Path`.

Назначение: MP4 validation helper: читает top-level boxes и проверяет, что segment file достаточно похож на валидный fMP4.

### line 985: `read_boxes`
Контекст: `free`.

Сигнатура: `fn read_boxes( file: &mut File, mut offset: u64, mut remaining: u64, ) -> std::io::Result<Vec<BoxInfo>>`.

Параметры: `file: &mut File, mut offset: u64, mut remaining: u64,`.

Назначение: MP4 validation helper: читает top-level boxes и проверяет, что segment file достаточно похож на валидный fMP4.

### line 1009: `read_box`
Контекст: `free`.

Сигнатура: `fn read_box(file: &mut File, offset: u64, remaining: u64) -> std::io::Result<BoxInfo>`.

Параметры: `file: &mut File, offset: u64, remaining: u64`.

Назначение: MP4 validation helper: читает top-level boxes и проверяет, что segment file достаточно похож на валидный fMP4.

### line 1055: `read_exact_at`
Контекст: `free`.

Сигнатура: `fn read_exact_at(file: &mut File, offset: u64, size: usize) -> std::io::Result<Vec<u8>>`.

Параметры: `file: &mut File, offset: u64, size: usize`.

Назначение: MP4 validation helper: читает top-level boxes и проверяет, что segment file достаточно похож на валидный fMP4.

### line 1062: `canonical_entries`
Контекст: `free`.

Сигнатура: `fn canonical_entries(entries: Vec<SegmentEntry>) -> Vec<SegmentEntry>`.

Параметры: `entries: Vec<SegmentEntry>`.

Назначение: Внутренний helper native segment index модуля.

### line 1081: `rebuild_resource_state`
Контекст: `free`.

Сигнатура: `fn rebuild_resource_state(state: &mut SegmentIndexResourceState)`.

Параметры: `state: &mut SegmentIndexResourceState`.

Назначение: Resource-state helper: управляет compact in-memory представлением segment index, interned relative paths и cached ranges.

### line 1092: `ranges_from_compact_entries`
Контекст: `free`.

Сигнатура: `fn ranges_from_compact_entries( entries: &[CompactSegmentEntry], segment_duration: f64, ) -> Vec<SegmentRange>`.

Параметры: `entries: &[CompactSegmentEntry], segment_duration: f64,`.

Назначение: Range/duration helper: сортирует entries, строит merged ranges и восстанавливает durations с учетом configured segment duration и license anchor.

### line 1108: `lower_bound_entries`
Контекст: `free`.

Сигнатура: `fn lower_bound_entries(entries: &[CompactSegmentEntry], target_unix: i64) -> usize`.

Параметры: `entries: &[CompactSegmentEntry], target_unix: i64`.

Назначение: Range/duration helper: сортирует entries, строит merged ranges и восстанавливает durations с учетом configured segment duration и license anchor.

### line 1125: `upper_bound_entries`
Контекст: `free`.

Сигнатура: `fn upper_bound_entries(entries: &[CompactSegmentEntry], target_unix: i64) -> usize`.

Параметры: `entries: &[CompactSegmentEntry], target_unix: i64`.

Назначение: Range/duration helper: сортирует entries, строит merged ranges и восстанавливает durations с учетом configured segment duration и license anchor.

### line 1142: `compare_entries`
Контекст: `free`.

Сигнатура: `fn compare_entries(left: &SegmentEntry, right: &SegmentEntry) -> Ordering`.

Параметры: `left: &SegmentEntry, right: &SegmentEntry`.

Назначение: Range/duration helper: сортирует entries, строит merged ranges и восстанавливает durations с учетом configured segment duration и license anchor.

### line 1148: `entry_priority`
Контекст: `free`.

Сигнатура: `fn entry_priority(entry: &SegmentEntry) -> i32`.

Параметры: `entry: &SegmentEntry`.

Назначение: Range/duration helper: сортирует entries, строит merged ranges и восстанавливает durations с учетом configured segment duration и license anchor.

### line 1154: `ranges_from_entries`
Контекст: `free`.

Сигнатура: `fn ranges_from_entries(entries: &[RangeEntry], segment_duration: f64) -> Vec<SegmentRange>`.

Параметры: `entries: &[RangeEntry], segment_duration: f64`.

Назначение: Range/duration helper: сортирует entries, строит merged ranges и восстанавливает durations с учетом configured segment duration и license anchor.

### line 1163: `ranges_from_entries_with_durations`
Контекст: `free`.

Сигнатура: `fn ranges_from_entries_with_durations( entries: &[RangeEntry], durations: &[f64], segment_duration: f64, ) -> Vec<SegmentRange>`.

Параметры: `entries: &[RangeEntry], durations: &[f64], segment_duration: f64,`.

Назначение: Range/duration helper: сортирует entries, строит merged ranges и восстанавливает durations с учетом configured segment duration и license anchor.

### line 1209: `ranges_from_entries_with_anchor`
Контекст: `free`.

Сигнатура: `fn ranges_from_entries_with_anchor( entries: &[RangeEntry], segment_duration: f64, ) -> Result<Vec<SegmentRange>, license_guard::NativeLicenseError>`.

Параметры: `entries: &[RangeEntry], segment_duration: f64,`.

Назначение: Range/duration helper: сортирует entries, строит merged ranges и восстанавливает durations с учетом configured segment duration и license anchor.

### line 1224: `normalize_entry_durations_with_anchor`
Контекст: `free`.

Сигнатура: `fn normalize_entry_durations_with_anchor( entries: &[RangeEntry], segment_duration: f64, ) -> Result<Option<Vec<f64>>, license_guard::NativeLicenseError>`.

Параметры: `entries: &[RangeEntry], segment_duration: f64,`.

Назначение: Range/duration helper: сортирует entries, строит merged ranges и восстанавливает durations с учетом configured segment duration и license anchor.

### line 1264: `inferred_durations`
Контекст: `free`.

Сигнатура: `fn inferred_durations(entries: &[RangeEntry], segment_duration: f64) -> Vec<f64>`.

Параметры: `entries: &[RangeEntry], segment_duration: f64`.

Назначение: Range/duration helper: сортирует entries, строит merged ranges и восстанавливает durations с учетом configured segment duration и license anchor.

### line 1287: `expected_duration`
Контекст: `free`.

Сигнатура: `fn expected_duration(entries: &[RangeEntry], segment_duration: f64) -> f64`.

Параметры: `entries: &[RangeEntry], segment_duration: f64`.

Назначение: Range/duration helper: сортирует entries, строит merged ranges и восстанавливает durations с учетом configured segment duration и license anchor.

### line 1311: `normal_delta`
Контекст: `free`.

Сигнатура: `fn normal_delta(delta: f64, expected_duration: f64) -> bool`.

Параметры: `delta: f64, expected_duration: f64`.

Назначение: Range/duration helper: сортирует entries, строит merged ranges и восстанавливает durations с учетом configured segment duration и license anchor.

### line 1315: `continuous`
Контекст: `free`.

Сигнатура: `fn continuous( current_end: f64, next_start: f64, next_duration: f64, segment_duration: f64, ) -> bool`.

Параметры: `current_end: f64, next_start: f64, next_duration: f64, segment_duration: f64,`.

Назначение: Range/duration helper: сортирует entries, строит merged ranges и восстанавливает durations с учетом configured segment duration и license anchor.

### line 1325: `range_entry_from_term`
Контекст: `free`.

Сигнатура: `fn range_entry_from_term(term: Term) -> NifResult<RangeEntry>`.

Параметры: `term: Term`.

Назначение: Term decode helper: безопасно читает Elixir terms/maps в Rust структуры с нормализацией optional числовых полей.

### line 1341: `segment_entry_from_term`
Контекст: `free`.

Сигнатура: `fn segment_entry_from_term(term: Term) -> NifResult<SegmentEntry>`.

Параметры: `term: Term`.

Назначение: Term decode helper: безопасно читает Elixir terms/maps в Rust структуры с нормализацией optional числовых полей.

### line 1367: `optional_i64`
Контекст: `free`.

Сигнатура: `fn optional_i64(term: Option<Term>) -> Option<i64>`.

Параметры: `term: Option<Term>`.

Назначение: Term decode helper: безопасно читает Elixir terms/maps в Rust структуры с нормализацией optional числовых полей.

### line 1371: `optional_exact_float`
Контекст: `free`.

Сигнатура: `fn optional_exact_float(term: Option<Term>) -> Option<f64>`.

Параметры: `term: Option<Term>`.

Назначение: Term decode helper: безопасно читает Elixir terms/maps в Rust структуры с нормализацией optional числовых полей.

### line 1381: `optional_number`
Контекст: `free`.

Сигнатура: `fn optional_number(term: Option<Term>) -> Option<f64>`.

Параметры: `term: Option<Term>`.

Назначение: Term decode helper: безопасно читает Elixir terms/maps в Rust структуры с нормализацией optional числовых полей.

### line 1390: `encode_entries`
Контекст: `free`.

Сигнатура: `fn encode_entries<'a>(env: Env<'a>, entries: &[SegmentEntry]) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, entries: &[SegmentEntry]`.

Назначение: Term encode helper: кодирует Rust entries/ranges/status в Elixir-compatible return terms.

### line 1398: `entry_term`
Контекст: `free`.

Сигнатура: `fn entry_term<'a>(env: Env<'a>, entry: &SegmentEntry) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, entry: &SegmentEntry`.

Назначение: Term encode helper: кодирует Rust entries/ranges/status в Elixir-compatible return terms.

### line 1432: `encode_ranges`
Контекст: `free`.

Сигнатура: `fn encode_ranges<'a>(env: Env<'a>, ranges: &[SegmentRange]) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, ranges: &[SegmentRange]`.

Назначение: Term encode helper: кодирует Rust entries/ranges/status в Elixir-compatible return terms.

### line 1440: `range_term`
Контекст: `free`.

Сигнатура: `fn range_term<'a>(env: Env<'a>, range: &SegmentRange) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, range: &SegmentRange`.

Назначение: Term encode helper: кодирует Rust entries/ranges/status в Elixir-compatible return terms.

### line 1457: `tests::parses_segment_filename_variants`
Контекст: `tests`.

Сигнатура: `fn parses_segment_filename_variants()`.

Параметры: `нет`.

Назначение: Unit-тест segment index: проверяет parsing, range merging или duration inference.

### line 1467: `tests::parses_relative_entries_without_file_io`
Контекст: `tests`.

Сигнатура: `fn parses_relative_entries_without_file_io()`.

Параметры: `нет`.

Назначение: Unit-тест segment index: проверяет parsing, range merging или duration inference.

### line 1479: `tests::builds_ranges_like_elixir_builder_for_long_gop`
Контекст: `tests`.

Сигнатура: `fn builds_ranges_like_elixir_builder_for_long_gop()`.

Параметры: `нет`.

Назначение: Unit-тест segment index: проверяет parsing, range merging или duration inference.

### line 1496: `tests::re_infers_integer_fallback_durations`
Контекст: `tests`.

Сигнатура: `fn re_infers_integer_fallback_durations()`.

Параметры: `нет`.

Назначение: Unit-тест segment index: проверяет parsing, range merging или duration inference.

### line 1513: `tests::keeps_exact_float_durations`
Контекст: `tests`.

Сигнатура: `fn keeps_exact_float_durations()`.

Параметры: `нет`.

Назначение: Unit-тест segment index: проверяет parsing, range merging или duration inference.

### line 1534: `tests::keeps_real_gaps_when_cadence_matches_config`
Контекст: `tests`.

Сигнатура: `fn keeps_real_gaps_when_cadence_matches_config()`.

Параметры: `нет`.

Назначение: Unit-тест segment index: проверяет parsing, range merging или duration inference.
