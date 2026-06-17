# `native/sesame_dvr_native/src/lib.rs`

Файл: `native/sesame_dvr_native/src/lib.rs`.

Основной Rustler NIF crate SesameDVR. В этом файле собраны FFmpeg ingest loop, direct archive fMP4 writer, NativeIoGateway, RawFileIO worker pool, MP4 patch/export/timelapse helpers, статическая картинка, WebRTC/SRT NIF entrypoints, runtime metrics и unit-тесты hotpath логики.

Документ ниже сгенерирован как полный function index по Rust `fn` из `lib.rs`: для каждой функции указан исходный line number, контекст `impl`/`tests`/`extern C`, полная сигнатура и параметры. Это важно для этого файла, потому что в нём есть повторяющиеся имена методов (`new`, `drop`, `as_str`) и тестовые helpers с теми же именами, что production helpers.

## Сводка по группам

- `Audio/codec`: 27 функций.
- `Direct archive`: 71 функций.
- `Ingest loop`: 8 функций.
- `MP4 patch/parser`: 30 функций.
- `NativeIoGateway`: 38 функций.
- `Other helpers`: 171 функций.
- `RawFileIO`: 15 функций.
- `Rustler NIF entrypoints`: 40 функций.
- `Static image ingest`: 21 функций.
- `Timelapse/export`: 11 функций.
- `Timestamp/duration`: 25 функций.
- `Video codec`: 42 функций.
- `tests`: 115 функций.
- Всего: 614 функций.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

### line 238: `NativeIoGatewayClass::all`
Контекст: `NativeIoGatewayClass`.

Сигнатура: `fn all() -> [Self; 6]`.

Параметры: `нет`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 249: `NativeIoGatewayClass::from_name`
Контекст: `NativeIoGatewayClass`.

Сигнатура: `fn from_name(name: &str) -> Option<Self>`.

Параметры: `name: &str`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 261: `NativeIoGatewayClass::name`
Контекст: `NativeIoGatewayClass`.

Сигнатура: `fn name(self) -> &'static str`.

Параметры: `self`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 329: `NativeIoGateway::new`
Контекст: `NativeIoGateway`.

Сигнатура: `fn new() -> Self`.

Параметры: `нет`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 336: `NativeIoGateway::grant_locked`
Контекст: `NativeIoGateway`.

Сигнатура: `fn grant_locked<'a>( &'a self, state: &mut NativeIoGatewayState, class: NativeIoGatewayClass, volume_id: String, bytes: usize, stats: *const IngestStats, wait_ns: Option<u64>, ) -> NativeIoGatewayPermit<'a>`.

Параметры: `&'a self, state: &mut NativeIoGatewayState, class: NativeIoGatewayClass, volume_id: String, bytes: usize, stats: *const IngestStats, wait_ns: Option<u64>,`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 415: `NativeIoGateway::acquire`
Контекст: `NativeIoGateway`.

Сигнатура: `fn acquire( &self, class: NativeIoGatewayClass, volume_id: &str, bytes: usize, stats: *const IngestStats, ) -> NativeIoGatewayPermit<'_>`.

Параметры: `&self, class: NativeIoGatewayClass, volume_id: &str, bytes: usize, stats: *const IngestStats,`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 484: `NativeIoGateway::try_acquire`
Контекст: `NativeIoGateway`.

Сигнатура: `fn try_acquire( &self, class: NativeIoGatewayClass, volume_id: &str, bytes: usize, stats: *const IngestStats, ) -> Option<NativeIoGatewayPermit<'_>>`.

Параметры: `&self, class: NativeIoGatewayClass, volume_id: &str, bytes: usize, stats: *const IngestStats,`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 510: `NativeIoGateway::release`
Контекст: `NativeIoGateway`.

Сигнатура: `fn release(&self, class: NativeIoGatewayClass, volume_id: &str, bytes: usize, held_ns: u64)`.

Параметры: `&self, class: NativeIoGatewayClass, volume_id: &str, bytes: usize, held_ns: u64`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 541: `NativeIoGateway::notify_config_changed`
Контекст: `NativeIoGateway`.

Сигнатура: `fn notify_config_changed(&self)`.

Параметры: `&self`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 546: `native_io_gateway_add_class_permit`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_add_class_permit(stats: &IngestStats, class: NativeIoGatewayClass)`.

Параметры: `stats: &IngestStats, class: NativeIoGatewayClass`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 565: `native_io_gateway_add_class_wait`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_add_class_wait( stats: &IngestStats, class: NativeIoGatewayClass, wait_ns: u64, )`.

Параметры: `stats: &IngestStats, class: NativeIoGatewayClass, wait_ns: u64,`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 607: `Drop for NativeIoGatewayPermit::drop`
Контекст: `Drop for NativeIoGatewayPermit`.

Сигнатура: `fn drop(&mut self)`.

Параметры: `&mut self`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 618: `native_io_gateway_can_start`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_can_start( state: &NativeIoGatewayState, class: NativeIoGatewayClass, volume_id: &str, bytes: usize, config: NativeIoGatewayConfig, ) -> bool`.

Параметры: `state: &NativeIoGatewayState, class: NativeIoGatewayClass, volume_id: &str, bytes: usize, config: NativeIoGatewayConfig,`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 633: `native_io_gateway_block_reasons`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_block_reasons( state: &NativeIoGatewayState, class: NativeIoGatewayClass, volume_id: &str, bytes: usize, config: NativeIoGatewayConfig, ) -> NativeIoGatewayBlockReasons`.

Параметры: `state: &NativeIoGatewayState, class: NativeIoGatewayClass, volume_id: &str, bytes: usize, config: NativeIoGatewayConfig,`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 670: `native_io_gateway_active_fits`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_active_fits(active: usize, limit: usize) -> bool`.

Параметры: `active: usize, limit: usize`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 674: `native_io_gateway_bytes_fit`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_bytes_fit(current: usize, bytes: usize, limit: usize) -> bool`.

Параметры: `current: usize, bytes: usize, limit: usize`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 678: `native_io_gateway_queue_fits`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_queue_fits( state: &NativeIoGatewayState, volume_id: &str, bytes: usize, config: NativeIoGatewayConfig, ) -> bool`.

Параметры: `state: &NativeIoGatewayState, volume_id: &str, bytes: usize, config: NativeIoGatewayConfig,`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 709: `native_io_gateway_queued_fits`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_queued_fits(queued: usize, limit: usize) -> bool`.

Параметры: `queued: usize, limit: usize`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 713: `native_io_gateway_queued_bytes_fit`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_queued_bytes_fit(queued_bytes: usize, bytes: usize, limit: usize) -> bool`.

Параметры: `queued_bytes: usize, bytes: usize, limit: usize`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 717: `native_io_gateway_weighted_priority_blocked`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_weighted_priority_blocked( state: &NativeIoGatewayState, volume: Option<&NativeIoGatewayVolumeState>, class: NativeIoGatewayClass, config: NativeIoGatewayConfig, ) -> bool`.

Параметры: `state: &NativeIoGatewayState, volume: Option<&NativeIoGatewayVolumeState>, class: NativeIoGatewayClass, config: NativeIoGatewayConfig,`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 740: `native_io_gateway_weighted_priority_blocked_for`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_weighted_priority_blocked_for( stats: &HashMap<NativeIoGatewayClass, NativeIoGatewayClassState>, class: NativeIoGatewayClass, total_active: usize, configured_limit: usize, ) -> bool`.

Параметры: `stats: &HashMap<NativeIoGatewayClass, NativeIoGatewayClassState>, class: NativeIoGatewayClass, total_active: usize, configured_limit: usize,`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 790: `native_io_gateway_effective_weight_capacity`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_effective_weight_capacity( total_active: usize, configured_limit: usize, ) -> usize`.

Параметры: `total_active: usize, configured_limit: usize,`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 801: `native_io_gateway_weighted_contenders`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_weighted_contenders( stats: &HashMap<NativeIoGatewayClass, NativeIoGatewayClassState>, class: NativeIoGatewayClass, ) -> Vec<NativeIoGatewayClass>`.

Параметры: `stats: &HashMap<NativeIoGatewayClass, NativeIoGatewayClassState>, class: NativeIoGatewayClass,`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 817: `native_io_gateway_weighted_share`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_weighted_share( active_limit: usize, class: NativeIoGatewayClass, total_weight: usize, ) -> usize`.

Параметры: `active_limit: usize, class: NativeIoGatewayClass, total_weight: usize,`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 829: `native_io_gateway_class_weight`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_class_weight(class: NativeIoGatewayClass) -> usize`.

Параметры: `class: NativeIoGatewayClass`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 852: `native_io_gateway_weight_value`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_weight_value(weight: &AtomicUsize) -> usize`.

Параметры: `weight: &AtomicUsize`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 856: `native_io_gateway_enqueue_waiter`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_enqueue_waiter( state: &mut NativeIoGatewayState, class: NativeIoGatewayClass, volume_id: &str, bytes: usize, block_reasons: NativeIoGatewayBlockReasons, )`.

Параметры: `state: &mut NativeIoGatewayState, class: NativeIoGatewayClass, volume_id: &str, bytes: usize, block_reasons: NativeIoGatewayBlockReasons,`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 885: `native_io_gateway_dequeue_waiter`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_dequeue_waiter( state: &mut NativeIoGatewayState, class: NativeIoGatewayClass, volume_id: &str, bytes: usize, )`.

Параметры: `state: &mut NativeIoGatewayState, class: NativeIoGatewayClass, volume_id: &str, bytes: usize,`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 916: `native_io_gateway_record_enqueue`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_record_enqueue( stats: &mut NativeIoGatewayClassState, bytes: usize, block_reasons: NativeIoGatewayBlockReasons, )`.

Параметры: `stats: &mut NativeIoGatewayClassState, bytes: usize, block_reasons: NativeIoGatewayBlockReasons,`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 940: `native_io_gateway_record_wait`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_record_wait( state: &mut NativeIoGatewayState, class: NativeIoGatewayClass, volume_id: &str, wait_ns: u64, )`.

Параметры: `state: &mut NativeIoGatewayState, class: NativeIoGatewayClass, volume_id: &str, wait_ns: u64,`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 961: `native_io_gateway_class_stats_mut`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_class_stats_mut( stats: &mut HashMap<NativeIoGatewayClass, NativeIoGatewayClassState>, class: NativeIoGatewayClass, ) -> &mut NativeIoGatewayClassState`.

Параметры: `stats: &mut HashMap<NativeIoGatewayClass, NativeIoGatewayClassState>, class: NativeIoGatewayClass,`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 968: `native_io_gateway_class_stats_snapshot`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_class_stats_snapshot( stats: &HashMap<NativeIoGatewayClass, NativeIoGatewayClassState>, class: NativeIoGatewayClass, ) -> NativeIoGatewayClassState`.

Параметры: `stats: &HashMap<NativeIoGatewayClass, NativeIoGatewayClassState>, class: NativeIoGatewayClass,`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 989: `RawFileIoWorkerPool::new`
Контекст: `RawFileIoWorkerPool`.

Сигнатура: `fn new() -> Self`.

Параметры: `нет`.

Назначение: RawFileIO helper: выполняет native файловую операцию, normalizes errors и/или возвращает результат в Elixir.

### line 1005: `RawFileIoWorkerPool::enqueue`
Контекст: `RawFileIoWorkerPool`.

Сигнатура: `fn enqueue(&self, job: RawFileIoJob) -> Result<(), mpsc::SendError<RawFileIoJob>>`.

Параметры: `&self, job: RawFileIoJob`.

Назначение: RawFileIO helper: выполняет native файловую операцию, normalizes errors и/или возвращает результат в Elixir.

### line 1010: `raw_file_io_worker_count`
Контекст: `free`.

Сигнатура: `fn raw_file_io_worker_count() -> usize`.

Параметры: `нет`.

Назначение: RawFileIO helper: выполняет native файловую операцию, normalizes errors и/или возвращает результат в Elixir.

### line 1019: `raw_file_io_worker_loop`
Контекст: `free`.

Сигнатура: `fn raw_file_io_worker_loop(receiver: Arc<Mutex<mpsc::Receiver<RawFileIoJob>>>)`.

Параметры: `receiver: Arc<Mutex<mpsc::Receiver<RawFileIoJob>>>`.

Назначение: RawFileIO helper: выполняет native файловую операцию, normalizes errors и/или возвращает результат в Elixir.

### line 1037: `raw_file_io_run_job`
Контекст: `free`.

Сигнатура: `fn raw_file_io_run_job(job: RawFileIoJob)`.

Параметры: `job: RawFileIoJob`.

Назначение: RawFileIO helper: выполняет native файловую операцию, normalizes errors и/или возвращает результат в Elixir.

### line 1051: `raw_file_io_send_result`
Контекст: `free`.

Сигнатура: `fn raw_file_io_send_result(pid: LocalPid, request_id: u64, result: std::io::Result<()>)`.

Параметры: `pid: LocalPid, request_id: u64, result: std::io::Result<()>`.

Назначение: RawFileIO helper: выполняет native файловую операцию, normalizes errors и/или возвращает результат в Elixir.

### line 1063: `raw_file_pwrite_owned`
Контекст: `free`.

Сигнатура: `fn raw_file_pwrite_owned(path: &str, writes: Vec<(u64, Vec<u8>)>) -> std::io::Result<()>`.

Параметры: `path: &str, writes: Vec<(u64, Vec<u8>)>`.

Назначение: RawFileIO helper: выполняет native файловую операцию, normalizes errors и/или возвращает результат в Elixir.

### line 1088: `IngestOutputMode::from_name`
Контекст: `IngestOutputMode`.

Сигнатура: `fn from_name(value: &str) -> Option<Self>`.

Параметры: `value: &str`.

Назначение: Метод enum/struct lifecycle: преобразует mode/state, возвращает строковое представление или освобождает native resource.

### line 1101: `IngestOutputMode::as_str`
Контекст: `IngestOutputMode`.

Сигнатура: `fn as_str(self) -> &'static str`.

Параметры: `self`.

Назначение: Метод enum/struct lifecycle: преобразует mode/state, возвращает строковое представление или освобождает native resource.

### line 1113: `IngestOutputMode::direct_archive_like`
Контекст: `IngestOutputMode`.

Сигнатура: `fn direct_archive_like(self) -> bool`.

Параметры: `self`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1120: `IngestOutputMode::archive_temp_only`
Контекст: `IngestOutputMode`.

Сигнатура: `fn archive_temp_only(self) -> bool`.

Параметры: `self`.

Назначение: Метод enum/struct lifecycle: преобразует mode/state, возвращает строковое представление или освобождает native resource.

### line 1133: `AudioCodecMode::from_name`
Контекст: `AudioCodecMode`.

Сигнатура: `fn from_name(value: &str) -> Option<Self>`.

Параметры: `value: &str`.

Назначение: Метод enum/struct lifecycle: преобразует mode/state, возвращает строковое представление или освобождает native resource.

### line 1142: `AudioCodecMode::as_str`
Контекст: `AudioCodecMode`.

Сигнатура: `fn as_str(self) -> &'static str`.

Параметры: `self`.

Назначение: Метод enum/struct lifecycle: преобразует mode/state, возвращает строковое представление или освобождает native resource.

### line 1151: `effective_audio_codec_name`
Контекст: `free`.

Сигнатура: `fn effective_audio_codec_name(copy_audio: bool, audio_codec: AudioCodecMode) -> &'static str`.

Параметры: `copy_audio: bool, audio_codec: AudioCodecMode`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 1166: `RtspTransport::from_name`
Контекст: `RtspTransport`.

Сигнатура: `fn from_name(value: &str) -> Option<Self>`.

Параметры: `value: &str`.

Назначение: RTSP option helper: нормализует transport/input options для FFmpeg open/read path.

### line 1174: `RtspTransport::as_str`
Контекст: `RtspTransport`.

Сигнатура: `fn as_str(self) -> &'static str`.

Параметры: `self`.

Назначение: RTSP option helper: нормализует transport/input options для FFmpeg open/read path.

### line 1303: `DirectArchiveOutput::context_mut`
Контекст: `DirectArchiveOutput`.

Сигнатура: `fn context_mut(&mut self) -> &mut format::context::Output`.

Параметры: `&mut self`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1307: `DirectArchiveOutput::flush`
Контекст: `DirectArchiveOutput`.

Сигнатура: `fn flush(&mut self)`.

Параметры: `&mut self`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1315: `Drop for DirectArchiveOutput::drop`
Контекст: `Drop for DirectArchiveOutput`.

Сигнатура: `fn drop(&mut self)`.

Параметры: `&mut self`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1335: `CustomAvioOutput::create`
Контекст: `CustomAvioOutput`.

Сигнатура: `fn create(path: &str, volume_id: &str, stats: &IngestStats) -> Result<Self, String>`.

Параметры: `path: &str, volume_id: &str, stats: &IngestStats`.

Назначение: Direct archive output helper: обслуживает custom AVIO/file writer, flush/seek/write callbacks и запись пакетов в FFmpeg output context.

### line 1384: `CustomAvioOutput::as_ptr`
Контекст: `CustomAvioOutput`.

Сигнатура: `fn as_ptr(&self) -> *mut ffi::AVIOContext`.

Параметры: `&self`.

Назначение: Direct archive output helper: обслуживает custom AVIO/file writer, flush/seek/write callbacks и запись пакетов в FFmpeg output context.

### line 1388: `CustomAvioOutput::flush`
Контекст: `CustomAvioOutput`.

Сигнатура: `fn flush(&self)`.

Параметры: `&self`.

Назначение: Direct archive output helper: обслуживает custom AVIO/file writer, flush/seek/write callbacks и запись пакетов в FFmpeg output context.

### line 1411: `Drop for CustomAvioOutput::drop`
Контекст: `Drop for CustomAvioOutput`.

Сигнатура: `fn drop(&mut self)`.

Параметры: `&mut self`.

Назначение: Direct archive output helper: обслуживает custom AVIO/file writer, flush/seek/write callbacks и запись пакетов в FFmpeg output context.

### line 1534: `flush_avio_file_writer`
Контекст: `free`.

Сигнатура: `fn flush_avio_file_writer(writer: &mut AvioFileWriter) -> Result<(), std::io::Error>`.

Параметры: `writer: &mut AvioFileWriter`.

Назначение: Direct archive output helper: обслуживает custom AVIO/file writer, flush/seek/write callbacks и запись пакетов в FFmpeg output context.

### line 1550: `avio_seek_from`
Контекст: `free`.

Сигнатура: `fn avio_seek_from(offset: i64, whence: libc::c_int) -> Result<SeekFrom, libc::c_int>`.

Параметры: `offset: i64, whence: libc::c_int`.

Назначение: Direct archive output helper: обслуживает custom AVIO/file writer, flush/seek/write callbacks и запись пакетов в FFmpeg output context.

### line 1567: `avio_error_code`
Контекст: `free`.

Сигнатура: `fn avio_error_code(error: &std::io::Error) -> libc::c_int`.

Параметры: `error: &std::io::Error`.

Назначение: Direct archive output helper: обслуживает custom AVIO/file writer, flush/seek/write callbacks и запись пакетов в FFmpeg output context.

### line 1571: `direct_archive_output_as`
Контекст: `free`.

Сигнатура: `fn direct_archive_output_as( path: &str, volume_id: &str, format_name: &str, stats: &IngestStats, ) -> Result<DirectArchiveOutput, String>`.

Параметры: `path: &str, volume_id: &str, format_name: &str, stats: &IngestStats,`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1611: `direct_archive_avio_buffer_size`
Контекст: `free`.

Сигнатура: `fn direct_archive_avio_buffer_size() -> usize`.

Параметры: `нет`.

Назначение: Direct archive output helper: обслуживает custom AVIO/file writer, flush/seek/write callbacks и запись пакетов в FFmpeg output context.

### line 1640: `DirectArchiveMuxMode::as_str`
Контекст: `DirectArchiveMuxMode`.

Сигнатура: `fn as_str(self) -> &'static str`.

Параметры: `self`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1647: `DirectArchiveMuxMode::as_usize`
Контекст: `DirectArchiveMuxMode`.

Сигнатура: `fn as_usize(self) -> usize`.

Параметры: `self`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1654: `DirectArchiveMuxMode::from_usize`
Контекст: `DirectArchiveMuxMode`.

Сигнатура: `fn from_usize(value: usize) -> Self`.

Параметры: `value: usize`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1669: `DirectArchiveMp4FragmentMode::as_str`
Контекст: `DirectArchiveMp4FragmentMode`.

Сигнатура: `fn as_str(self) -> &'static str`.

Параметры: `self`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1676: `DirectArchiveMp4FragmentMode::movflags`
Контекст: `DirectArchiveMp4FragmentMode`.

Сигнатура: `fn movflags(self) -> &'static str`.

Параметры: `self`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1684: `direct_archive_mp4_fragment_mode`
Контекст: `free`.

Сигнатура: `fn direct_archive_mp4_fragment_mode() -> DirectArchiveMp4FragmentMode`.

Параметры: `нет`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1689: `direct_archive_mp4_fragment_mode_from_value`
Контекст: `free`.

Сигнатура: `fn direct_archive_mp4_fragment_mode_from_value( value: Option<&str>, ) -> DirectArchiveMp4FragmentMode`.

Параметры: `value: Option<&str>,`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1719: `DirectArchiveVideoTimelineRepairMode::as_str`
Контекст: `DirectArchiveVideoTimelineRepairMode`.

Сигнатура: `fn as_str(self) -> &'static str`.

Параметры: `self`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1727: `DirectArchiveVideoTimelineRepairMode::as_usize`
Контекст: `DirectArchiveVideoTimelineRepairMode`.

Сигнатура: `fn as_usize(self) -> usize`.

Параметры: `self`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1731: `DirectArchiveVideoTimelineRepairMode::from_usize`
Контекст: `DirectArchiveVideoTimelineRepairMode`.

Сигнатура: `fn from_usize(value: usize) -> Self`.

Параметры: `value: usize`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1740: `direct_archive_video_timeline_repair_mode`
Контекст: `free`.

Сигнатура: `fn direct_archive_video_timeline_repair_mode() -> DirectArchiveVideoTimelineRepairMode`.

Параметры: `нет`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1746: `direct_archive_effective_video_timeline_repair_mode`
Контекст: `free`.

Сигнатура: `fn direct_archive_effective_video_timeline_repair_mode( override_mode: Option<DirectArchiveVideoTimelineRepairMode>, ) -> (DirectArchiveVideoTimelineRepairMode, &'static str)`.

Параметры: `override_mode: Option<DirectArchiveVideoTimelineRepairMode>,`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1755: `direct_archive_video_timeline_repair_mode_from_value`
Контекст: `free`.

Сигнатура: `fn direct_archive_video_timeline_repair_mode_from_value( value: Option<&str>, ) -> DirectArchiveVideoTimelineRepairMode`.

Параметры: `value: Option<&str>,`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1769: `direct_archive_video_timeline_repair_mode_override_from_value`
Контекст: `free`.

Сигнатура: `fn direct_archive_video_timeline_repair_mode_override_from_value( value: Option<&str>, ) -> Option<DirectArchiveVideoTimelineRepairMode>`.

Параметры: `value: Option<&str>,`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1787: `direct_archive_store_video_timeline_repair_mode`
Контекст: `free`.

Сигнатура: `fn direct_archive_store_video_timeline_repair_mode(mode: DirectArchiveVideoTimelineRepairMode)`.

Параметры: `mode: DirectArchiveVideoTimelineRepairMode`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1791: `direct_archive_store_video_timeline_repair_mode_from_env`
Контекст: `free`.

Сигнатура: `fn direct_archive_store_video_timeline_repair_mode_from_env()`.

Параметры: `нет`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1802: `PartialEq for ReadyMuxPacket::eq`
Контекст: `PartialEq for ReadyMuxPacket`.

Сигнатура: `fn eq(&self, other: &Self) -> bool`.

Параметры: `&self, other: &Self`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1820: `PartialOrd for ReadyMuxPacket::partial_cmp`
Контекст: `PartialOrd for ReadyMuxPacket`.

Сигнатура: `fn partial_cmp(&self, other: &Self) -> Option<CmpOrdering>`.

Параметры: `&self, other: &Self`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1826: `Ord for ReadyMuxPacket::cmp`
Контекст: `Ord for ReadyMuxPacket`.

Сигнатура: `fn cmp(&self, other: &Self) -> CmpOrdering`.

Параметры: `&self, other: &Self`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 1850: `DirectArchiveTimelineState::new`
Контекст: `DirectArchiveTimelineState`.

Сигнатура: `fn new(stream_count: usize) -> Self`.

Параметры: `stream_count: usize`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 2064: `IngestStats::new`
Контекст: `IngestStats`.

Сигнатура: `fn new( camera_name: String, thread_name: String, copy_audio: bool, webrtc_fast_start: bool, audio_codec: AudioCodecMode, rtsp_transport: RtspTransport, is_rtsp_source: bool, input_options: Vec<(String, String)>, output_mode: IngestOutputMode, direct_video_timeline_repair_mode_override: Option<DirectArchiveVideoTimelineRepairMode>, timestamp_plan: &license_guard::IngestTimestampPlan, archive_target_plan_enabled: bool, ) -> Self`.

Параметры: `camera_name: String, thread_name: String, copy_audio: bool, webrtc_fast_start: bool, audio_codec: AudioCodecMode, rtsp_transport: RtspTransport, is_rtsp_source: bool, input_options: Vec<(String, String)>, output_mode: IngestOutputMode, direct_video_timeline_repair_mode_override: Option<DirectArchiveVideoTimelineRepairMode>, timestamp_plan: &license_guard::IngestTimestampPlan, archive_target_plan_enabled: bool,`.

Назначение: Метод enum/struct lifecycle: преобразует mode/state, возвращает строковое представление или освобождает native resource.

### line 2234: `AudioAacTranscoder::new`
Контекст: `AudioAacTranscoder`.

Сигнатура: `fn new(ist: &ffmpeg::format::stream::Stream<'_>, mapped: usize) -> Result<Self, String>`.

Параметры: `ist: &ffmpeg::format::stream::Stream<'_>, mapped: usize`.

Назначение: Метод enum/struct lifecycle: преобразует mode/state, возвращает строковое представление или освобождает native resource.

### line 2318: `AudioAacTranscoder::transcode_packet`
Контекст: `AudioAacTranscoder`.

Сигнатура: `fn transcode_packet( &mut self, mut packet: ffmpeg::Packet, packet_time_base: Rational, ) -> Result<Vec<ffmpeg::Packet>, String>`.

Параметры: `&mut self, mut packet: ffmpeg::Packet, packet_time_base: Rational,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 2330: `AudioAacTranscoder::flush`
Контекст: `AudioAacTranscoder`.

Сигнатура: `fn flush(&mut self) -> Result<Vec<ffmpeg::Packet>, String>`.

Параметры: `&mut self`.

Назначение: Метод enum/struct lifecycle: преобразует mode/state, возвращает строковое представление или освобождает native resource.

### line 2349: `AudioAacTranscoder::receive_decoded_frames`
Контекст: `AudioAacTranscoder`.

Сигнатура: `fn receive_decoded_frames(&mut self) -> Result<Vec<ffmpeg::Packet>, String>`.

Параметры: `&mut self`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 2375: `AudioAacTranscoder::drain_filtered_frames`
Контекст: `AudioAacTranscoder`.

Сигнатура: `fn drain_filtered_frames(&mut self, packets: &mut Vec<ffmpeg::Packet>) -> Result<(), String>`.

Параметры: `&mut self, packets: &mut Vec<ffmpeg::Packet>`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 2399: `AudioAacTranscoder::send_frame_to_encoder`
Контекст: `AudioAacTranscoder`.

Сигнатура: `fn send_frame_to_encoder( &mut self, frame: &frame::Audio, packets: &mut Vec<ffmpeg::Packet>, ) -> Result<(), String>`.

Параметры: `&mut self, frame: &frame::Audio, packets: &mut Vec<ffmpeg::Packet>,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 2416: `AudioAacTranscoder::drain_encoded_packets`
Контекст: `AudioAacTranscoder`.

Сигнатура: `fn drain_encoded_packets(&mut self, packets: &mut Vec<ffmpeg::Packet>) -> Result<(), String>`.

Параметры: `&mut self, packets: &mut Vec<ffmpeg::Packet>`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 2438: `stamp_generated_audio_packet`
Контекст: `free`.

Сигнатура: `fn stamp_generated_audio_packet( packet: &mut ffmpeg::Packet, next_pts: &mut i64, fallback_duration: i64, )`.

Параметры: `packet: &mut ffmpeg::Packet, next_pts: &mut i64, fallback_duration: i64,`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 2451: `build_audio_aac_filter`
Контекст: `free`.

Сигнатура: `fn build_audio_aac_filter( input_time_base: Rational, input_format: ffmpeg::format::Sample, input_channel_layout: ffmpeg::ChannelLayout, input_sample_rate: u32, output_sample_rate: u32, encoder: &codec::encoder::audio::Encoder, ) -> Result<filter::Graph, String>`.

Параметры: `input_time_base: Rational, input_format: ffmpeg::format::Sample, input_channel_layout: ffmpeg::ChannelLayout, input_sample_rate: u32, output_sample_rate: u32, encoder: &codec::encoder::audio::Encoder,`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 2525: `aac_audio_filter_spec`
Контекст: `free`.

Сигнатура: `fn aac_audio_filter_spec( output_sample_rate: u32, output_format: ffmpeg::format::Sample, output_channel_layout: ffmpeg::ChannelLayout, ) -> String`.

Параметры: `output_sample_rate: u32, output_format: ffmpeg::format::Sample, output_channel_layout: ffmpeg::ChannelLayout,`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 2539: `audio_decoder_channel_layout`
Контекст: `free`.

Сигнатура: `fn audio_decoder_channel_layout(decoder: &codec::decoder::Audio) -> ffmpeg::ChannelLayout`.

Параметры: `decoder: &codec::decoder::Audio`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 2548: `default_aac_bit_rate`
Контекст: `free`.

Сигнатура: `fn default_aac_bit_rate(channels: i32) -> usize`.

Параметры: `channels: i32`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 2556: `hls_aac_transcode_sample_rate`
Контекст: `free`.

Сигнатура: `fn hls_aac_transcode_sample_rate() -> u32`.

Параметры: `нет`.

Назначение: HLS/input helper: определяет HLS/audio compatibility или обслуживает переоткрытие HLS source для direct archive.

### line 2560: `audio_filter_input_sample_rate`
Контекст: `free`.

Сигнатура: `fn audio_filter_input_sample_rate( decoder_sample_rate: u32, input_parameters: &codec::Parameters, fallback_sample_rate: u32, ) -> u32`.

Параметры: `decoder_sample_rate: u32, input_parameters: &codec::Parameters, fallback_sample_rate: u32,`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 2572: `audio_parameters_sample_rate`
Контекст: `free`.

Сигнатура: `fn audio_parameters_sample_rate(parameters: &codec::Parameters) -> Option<u32>`.

Параметры: `parameters: &codec::Parameters`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 2576: `ffmpeg_again_or_eof`
Контекст: `free`.

Сигнатура: `fn ffmpeg_again_or_eof(error: &ffmpeg::Error) -> bool`.

Параметры: `error: &ffmpeg::Error`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 2580: `ffmpeg_eagain`
Контекст: `free`.

Сигнатура: `fn ffmpeg_eagain(error: &ffmpeg::Error) -> bool`.

Параметры: `error: &ffmpeg::Error`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 2608: `av_bsf_get_by_name`
Контекст: `free`.

Сигнатура: `fn av_bsf_get_by_name(name: *const libc::c_char) -> *const AVBitStreamFilterCompat`.

Параметры: `name: *const libc::c_char`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 2609: `av_bsf_alloc`
Контекст: `free`.

Сигнатура: `fn av_bsf_alloc( filter: *const AVBitStreamFilterCompat, ctx: *mut *mut AVBSFContextCompat, ) -> libc::c_int`.

Параметры: `filter: *const AVBitStreamFilterCompat, ctx: *mut *mut AVBSFContextCompat,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 2613: `av_bsf_init`
Контекст: `free`.

Сигнатура: `fn av_bsf_init(ctx: *mut AVBSFContextCompat) -> libc::c_int`.

Параметры: `ctx: *mut AVBSFContextCompat`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 2614: `av_bsf_free`
Контекст: `free`.

Сигнатура: `fn av_bsf_free(ctx: *mut *mut AVBSFContextCompat)`.

Параметры: `ctx: *mut *mut AVBSFContextCompat`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 2615: `av_bsf_send_packet`
Контекст: `free`.

Сигнатура: `fn av_bsf_send_packet(ctx: *mut AVBSFContextCompat, pkt: *mut ffi::AVPacket) -> libc::c_int`.

Параметры: `ctx: *mut AVBSFContextCompat, pkt: *mut ffi::AVPacket`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 2616: `av_bsf_receive_packet`
Контекст: `free`.

Сигнатура: `fn av_bsf_receive_packet(ctx: *mut AVBSFContextCompat, pkt: *mut ffi::AVPacket) -> libc::c_int`.

Параметры: `ctx: *mut AVBSFContextCompat, pkt: *mut ffi::AVPacket`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 2625: `BitstreamFilter::aac_adtstoasc`
Контекст: `BitstreamFilter`.

Сигнатура: `fn aac_adtstoasc(parameters: &codec::Parameters, time_base: Rational) -> Result<Self, String>`.

Параметры: `parameters: &codec::Parameters, time_base: Rational`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 2629: `BitstreamFilter::extract_extradata`
Контекст: `BitstreamFilter`.

Сигнатура: `fn extract_extradata( parameters: &codec::Parameters, time_base: Rational, ) -> Result<Self, String>`.

Параметры: `parameters: &codec::Parameters, time_base: Rational,`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 2641: `BitstreamFilter::new`
Контекст: `BitstreamFilter`.

Сигнатура: `fn new( name: &str, parameters: &codec::Parameters, time_base: Rational, error_prefix: &'static str, ) -> Result<Self, String>`.

Параметры: `name: &str, parameters: &codec::Parameters, time_base: Rational, error_prefix: &'static str,`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 2695: `BitstreamFilter::output_parameters`
Контекст: `BitstreamFilter`.

Сигнатура: `fn output_parameters(&self) -> Result<codec::Parameters, String>`.

Параметры: `&self`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 2712: `BitstreamFilter::filter_packet`
Контекст: `BitstreamFilter`.

Сигнатура: `fn filter_packet(&mut self, mut packet: ffmpeg::Packet) -> Result<Vec<ffmpeg::Packet>, String>`.

Параметры: `&mut self, mut packet: ffmpeg::Packet`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 2752: `Drop for BitstreamFilter::drop`
Контекст: `Drop for BitstreamFilter`.

Сигнатура: `fn drop(&mut self)`.

Параметры: `&mut self`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 2779: `format_av_error`
Контекст: `free`.

Сигнатура: `fn format_av_error(prefix: &str, code: libc::c_int) -> String`.

Параметры: `prefix: &str, code: libc::c_int`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 2783: `reserve_ingest_session`
Контекст: `free`.

Сигнатура: `fn reserve_ingest_session() -> Result<(), license_guard::NativeLicenseError>`.

Параметры: `нет`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 2802: `release_ingest_session`
Контекст: `free`.

Сигнатура: `fn release_ingest_session()`.

Параметры: `нет`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 2808: `load`
Контекст: `free`.

Сигнатура: `fn load(env: Env, _term: Term) -> bool`.

Параметры: `env: Env, _term: Term`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 2819: `nif_version`
Контекст: `free`.

Сигнатура: `fn nif_version() -> NifResult<String>`.

Параметры: `нет`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 2827: `nif_native_io_gateway_acquire`
Контекст: `free`.

Сигнатура: `fn nif_native_io_gateway_acquire<'a>( env: Env<'a>, class_name: String, volume_id: String, bytes: u64, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, class_name: String, volume_id: String, bytes: u64,`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 2857: `nif_native_io_gateway_release`
Контекст: `free`.

Сигнатура: `fn nif_native_io_gateway_release(resource: ResourceArc<NativeIoGatewayPermitResource>) -> Atom`.

Параметры: `resource: ResourceArc<NativeIoGatewayPermitResource>`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 2866: `nif_native_io_gateway_configure`
Контекст: `free`.

Сигнатура: `fn nif_native_io_gateway_configure( global_max_active: u64, volume_max_active: u64, global_max_queued: u64, volume_max_queued: u64, global_max_queued_bytes: u64, volume_max_queued_bytes: u64, global_max_inflight_bytes: u64, volume_max_inflight_bytes: u64, archive_write_weight: u64, archive_commit_weight: u64, index_write_weight: u64, delete_file_weight: u64, delete_dir_weight: u64, repair_background_weight: u64, ) -> Atom`.

Параметры: `global_max_active: u64, volume_max_active: u64, global_max_queued: u64, volume_max_queued: u64, global_max_queued_bytes: u64, volume_max_queued_bytes: u64, global_max_inflight_bytes: u64, volume_max_inflight_bytes: u64, archive_write_weight: u64, archive_commit_weight: u64, index_write_weight: u64, delete_file_weight: u64, delete_dir_weight: u64, repair_background_weight: u64,`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 2906: `nif_direct_archive_configure`
Контекст: `free`.

Сигнатура: `fn nif_direct_archive_configure(video_timeline_repair_mode: String) -> Atom`.

Параметры: `video_timeline_repair_mode: String`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 2915: `nif_native_io_gateway_stats`
Контекст: `free`.

Сигнатура: `fn nif_native_io_gateway_stats<'a>(env: Env<'a>) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 2993: `nif_raw_file_write`
Контекст: `free`.

Сигнатура: `fn nif_raw_file_write<'a>( env: Env<'a>, path: String, payload: Binary<'a>, append: bool, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, path: String, payload: Binary<'a>, append: bool,`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3016: `nif_raw_file_pwrite_async`
Контекст: `free`.

Сигнатура: `fn nif_raw_file_pwrite_async<'a>( env: Env<'a>, path: String, writes: Vec<(u64, Binary<'a>)>, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, path: String, writes: Vec<(u64, Binary<'a>)>,`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3043: `nif_raw_file_pwrite`
Контекст: `free`.

Сигнатура: `fn nif_raw_file_pwrite<'a>( env: Env<'a>, path: String, writes: Vec<(u64, Binary<'a>)>, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, path: String, writes: Vec<(u64, Binary<'a>)>,`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3056: `raw_file_pwrite_all`
Контекст: `free`.

Сигнатура: `fn raw_file_pwrite_all<'a>( file: &mut fs::File, writes: Vec<(u64, Binary<'a>)>, ) -> std::io::Result<()>`.

Параметры: `file: &mut fs::File, writes: Vec<(u64, Binary<'a>)>,`.

Назначение: RawFileIO helper: выполняет native файловую операцию, normalizes errors и/или возвращает результат в Elixir.

### line 3068: `raw_file_write_all_at`
Контекст: `free`.

Сигнатура: `fn raw_file_write_all_at( file: &mut fs::File, mut offset: u64, mut payload: &[u8], ) -> std::io::Result<()>`.

Параметры: `file: &mut fs::File, mut offset: u64, mut payload: &[u8],`.

Назначение: RawFileIO helper: выполняет native файловую операцию, normalizes errors и/или возвращает результат в Elixir.

### line 3093: `raw_file_write_all_at`
Контекст: `free`.

Сигнатура: `fn raw_file_write_all_at(file: &mut fs::File, offset: u64, payload: &[u8]) -> std::io::Result<()>`.

Параметры: `file: &mut fs::File, offset: u64, payload: &[u8]`.

Назначение: RawFileIO helper: выполняет native файловую операцию, normalizes errors и/или возвращает результат в Elixir.

### line 3099: `nif_raw_file_rename`
Контекст: `free`.

Сигнатура: `fn nif_raw_file_rename<'a>(env: Env<'a>, source: String, target: String) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, source: String, target: String`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3104: `nif_raw_file_rm`
Контекст: `free`.

Сигнатура: `fn nif_raw_file_rm<'a>(env: Env<'a>, path: String) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, path: String`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3109: `nif_raw_file_rmdir`
Контекст: `free`.

Сигнатура: `fn nif_raw_file_rmdir<'a>(env: Env<'a>, path: String) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, path: String`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3114: `nif_raw_file_rm_rf`
Контекст: `free`.

Сигнатура: `fn nif_raw_file_rm_rf<'a>(env: Env<'a>, path: String) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, path: String`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3119: `nif_raw_file_rm_batch`
Контекст: `free`.

Сигнатура: `fn nif_raw_file_rm_batch<'a>( env: Env<'a>, paths: Vec<String>, recursive: bool, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, paths: Vec<String>, recursive: bool,`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3143: `raw_file_io_result_term`
Контекст: `free`.

Сигнатура: `fn raw_file_io_result_term<'a>(env: Env<'a>, result: std::io::Result<()>) -> Term<'a>`.

Параметры: `env: Env<'a>, result: std::io::Result<()>`.

Назначение: RawFileIO helper: выполняет native файловую операцию, normalizes errors и/или возвращает результат в Elixir.

### line 3150: `raw_file_rm_rf_term`
Контекст: `free`.

Сигнатура: `fn raw_file_rm_rf_term<'a>(env: Env<'a>, path: &str) -> Term<'a>`.

Параметры: `env: Env<'a>, path: &str`.

Назначение: RawFileIO helper: выполняет native файловую операцию, normalizes errors и/или возвращает результат в Elixir.

### line 3167: `raw_file_remove_tree`
Контекст: `free`.

Сигнатура: `fn raw_file_remove_tree(path: &str) -> std::io::Result<RawFileRemoveTreeStatus>`.

Параметры: `path: &str`.

Назначение: RawFileIO helper: выполняет native файловую операцию, normalizes errors и/или возвращает результат в Elixir.

### line 3188: `raw_file_unsafe_path`
Контекст: `free`.

Сигнатура: `fn raw_file_unsafe_path(path: &str) -> bool`.

Параметры: `path: &str`.

Назначение: RawFileIO helper: выполняет native файловую операцию, normalizes errors и/или возвращает результат в Elixir.

### line 3200: `raw_file_error_atom`
Контекст: `free`.

Сигнатура: `fn raw_file_error_atom(error: &std::io::Error) -> Atom`.

Параметры: `error: &std::io::Error`.

Назначение: RawFileIO helper: выполняет native файловую операцию, normalizes errors и/или возвращает результат в Elixir.

### line 3222: `native_io_gateway_class_stats_term`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_class_stats_term<'a>( env: Env<'a>, class: NativeIoGatewayClass, stats: &NativeIoGatewayClassState, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, class: NativeIoGatewayClass, stats: &NativeIoGatewayClassState,`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 3256: `nif_start`
Контекст: `free`.

Сигнатура: `fn nif_start<'a>( env: Env<'a>, camera_name: String, source: String, playlist_path: String, segment_pattern: String, init_filename: String, segment_duration: f64, rtsp_transport: String, copy_audio: bool, webrtc_fast_start: bool, audio_codec: String, direct_video_timeline_repair_mode: String, output_mode: String, archive_target_plan_json: String, target_request_pid: Option<LocalPid>, commit_event_pid: Option<LocalPid>, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, camera_name: String, source: String, playlist_path: String, segment_pattern: String, init_filename: String, segment_duration: f64, rtsp_transport: String, copy_audio: bool, webrtc_fast_start: bool, audio_codec: String, direct_video_timeline_repair_mode: String, output_mode: String, archive_target_plan_json: String, target_request_pid: Option<LocalPid>, commit_event_pid: Option<LocalPid>,`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3431: `nif_srt_router_start`
Контекст: `free`.

Сигнатура: `fn nif_srt_router_start<'a>( env: Env<'a>, bind_host: String, port: u16, latency_ms: u64, passphrase: Option<String>, pbkeylen: u16, local_connect_timeout_ms: u64, event_pid: LocalPid, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, bind_host: String, port: u16, latency_ms: u64, passphrase: Option<String>, pbkeylen: u16, local_connect_timeout_ms: u64, event_pid: LocalPid,`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3465: `nif_srt_router_set_routes`
Контекст: `free`.

Сигнатура: `fn nif_srt_router_set_routes<'a>( env: Env<'a>, resource: ResourceArc<srt_router::SrtRouterResource>, routes: Vec<(String, String, u16)>, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, resource: ResourceArc<srt_router::SrtRouterResource>, routes: Vec<(String, String, u16)>,`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3477: `nif_srt_router_stop`
Контекст: `free`.

Сигнатура: `fn nif_srt_router_stop<'a>( env: Env<'a>, resource: ResourceArc<srt_router::SrtRouterResource>, timeout_ms: u64, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, resource: ResourceArc<srt_router::SrtRouterResource>, timeout_ms: u64,`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3489: `nif_srt_router_stats`
Контекст: `free`.

Сигнатура: `fn nif_srt_router_stats<'a>( env: Env<'a>, resource: ResourceArc<srt_router::SrtRouterResource>, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, resource: ResourceArc<srt_router::SrtRouterResource>,`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3497: `nif_static_image_fmp4_segment`
Контекст: `free`.

Сигнатура: `fn nif_static_image_fmp4_segment<'a>( env: Env<'a>, camera_name: String, source: String, segment_duration: f64, base_decode_time_ms: i64, fragment_sequence_number: u32, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, camera_name: String, source: String, segment_duration: f64, base_decode_time_ms: i64, fragment_sequence_number: u32,`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3531: `nif_webrtc_whep_offer`
Контекст: `free`.

Сигнатура: `fn nif_webrtc_whep_offer( camera_name: String, offer_sdp: String, video_codec: String, audio_codec: String, udp_port_min: u16, udp_port_max: u16, ) -> NifResult<(Atom, String, String)>`.

Параметры: `camera_name: String, offer_sdp: String, video_codec: String, audio_codec: String, udp_port_min: u16, udp_port_max: u16,`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3590: `nif_webrtc_static_image_whep_offer`
Контекст: `free`.

Сигнатура: `fn nif_webrtc_static_image_whep_offer( camera_name: String, source: String, offer_sdp: String, udp_port_min: u16, udp_port_max: u16, ) -> NifResult<(Atom, String, String)>`.

Параметры: `camera_name: String, source: String, offer_sdp: String, udp_port_min: u16, udp_port_max: u16,`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3653: `nif_webrtc_add_ice_candidate`
Контекст: `free`.

Сигнатура: `fn nif_webrtc_add_ice_candidate( camera_name: String, session_id: String, candidate: String, sdp_mid: String, sdp_mline_index: i32, username_fragment: String, ) -> (Atom, String)`.

Параметры: `camera_name: String, session_id: String, candidate: String, sdp_mid: String, sdp_mline_index: i32, username_fragment: String,`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3693: `nif_webrtc_close`
Контекст: `free`.

Сигнатура: `fn nif_webrtc_close(session_id: String) -> Atom`.

Параметры: `session_id: String`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3699: `nif_webrtc_sessions`
Контекст: `free`.

Сигнатура: `fn nif_webrtc_sessions() -> Vec<(String, String, u64, u64, bool, String, bool)>`.

Параметры: `нет`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3717: `nif_stop`
Контекст: `free`.

Сигнатура: `fn nif_stop(resource: ResourceArc<IngestResource>, timeout_ms: u64) -> (Atom, String)`.

Параметры: `resource: ResourceArc<IngestResource>, timeout_ms: u64`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3727: `nif_request_stop`
Контекст: `free`.

Сигнатура: `fn nif_request_stop(resource: ResourceArc<IngestResource>) -> (Atom, String)`.

Параметры: `resource: ResourceArc<IngestResource>`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3733: `nif_ingest_threads`
Контекст: `free`.

Сигнатура: `fn nif_ingest_threads() -> Vec<(i64, String, String, String)>`.

Параметры: `нет`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3738: `nif_stop_ingest_thread`
Контекст: `free`.

Сигнатура: `fn nif_stop_ingest_thread(native_thread_id: i64) -> (Atom, String)`.

Параметры: `native_thread_id: i64`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3746: `nif_alive`
Контекст: `free`.

Сигнатура: `fn nif_alive(resource: ResourceArc<IngestResource>) -> bool`.

Параметры: `resource: ResourceArc<IngestResource>`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3760: `nif_status`
Контекст: `free`.

Сигнатура: `fn nif_status(resource: ResourceArc<IngestResource>) -> (Atom, String)`.

Параметры: `resource: ResourceArc<IngestResource>`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 3769: `nif_stats`
Контекст: `free`.

Сигнатура: `fn nif_stats<'a>(env: Env<'a>, resource: ResourceArc<IngestResource>) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, resource: ResourceArc<IngestResource>`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 4248: `nif_resolve_archive_target`
Контекст: `free`.

Сигнатура: `fn nif_resolve_archive_target( request_id: u64, ok: bool, volume_id: String, tmp_path: String, segment_path: String, relative: String, hour_key: String, reason: String, ) -> Atom`.

Параметры: `request_id: u64, ok: bool, volume_id: String, tmp_path: String, segment_path: String, relative: String, hour_key: String, reason: String,`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 4282: `archive_target_plan_from_json`
Контекст: `free`.

Сигнатура: `fn archive_target_plan_from_json(raw: &str) -> Result<Option<ArchiveTargetPlan>, String>`.

Параметры: `raw: &str`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4346: `select_archive_target`
Контекст: `free`.

Сигнатура: `fn select_archive_target( config: &IngestConfig, stats: &IngestStats, unix_ms: u64, timeout: Duration, ) -> Result<ArchiveTarget, String>`.

Параметры: `config: &IngestConfig, stats: &IngestStats, unix_ms: u64, timeout: Duration,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4359: `archive_target_from_plan`
Контекст: `free`.

Сигнатура: `fn archive_target_from_plan( config: &IngestConfig, stats: &IngestStats, plan: &ArchiveTargetPlan, unix_ms: u64, ) -> Result<ArchiveTarget, String>`.

Параметры: `config: &IngestConfig, stats: &IngestStats, plan: &ArchiveTargetPlan, unix_ms: u64,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4396: `archive_target_plan_volume`
Контекст: `free`.

Сигнатура: `fn archive_target_plan_volume( plan: &ArchiveTargetPlan, ) -> Result<&ArchiveTargetPlanVolume, String>`.

Параметры: `plan: &ArchiveTargetPlan,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4415: `archive_fmp4_target_parts`
Контекст: `free`.

Сигнатура: `fn archive_fmp4_target_parts(unix_ms: u64) -> Result<(String, String, String), String>`.

Параметры: `unix_ms: u64`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4433: `path_to_string`
Контекст: `free`.

Сигнатура: `fn path_to_string(path: PathBuf) -> Result<String, String>`.

Параметры: `path: PathBuf`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4439: `request_archive_target`
Контекст: `free`.

Сигнатура: `fn request_archive_target( config: &IngestConfig, stats: &IngestStats, unix_ms: u64, timeout: Duration, ) -> Result<ArchiveTarget, String>`.

Параметры: `config: &IngestConfig, stats: &IngestStats, unix_ms: u64, timeout: Duration,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4513: `record_archive_target_wait`
Контекст: `free`.

Сигнатура: `fn record_archive_target_wait(stats: &IngestStats, start: Instant)`.

Параметры: `stats: &IngestStats, start: Instant`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4521: `ensure_archive_target_parent`
Контекст: `free`.

Сигнатура: `fn ensure_archive_target_parent(shared: &SharedState, path: &str) -> Result<(), String>`.

Параметры: `shared: &SharedState, path: &str`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4550: `remove_archive_target_request`
Контекст: `free`.

Сигнатура: `fn remove_archive_target_request(request_id: u64)`.

Параметры: `request_id: u64`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4556: `notify_archive_segment_committed`
Контекст: `free`.

Сигнатура: `fn notify_archive_segment_committed( config: &IngestConfig, target: &ArchiveTarget, unix_ms: u64, duration: f64, mp4_info: Option<&DirectArchiveMp4Info>, )`.

Параметры: `config: &IngestConfig, target: &ArchiveTarget, unix_ms: u64, duration: f64, mp4_info: Option<&DirectArchiveMp4Info>,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4596: `direct_archive_metadata_term`
Контекст: `free`.

Сигнатура: `fn direct_archive_metadata_term<'a>( env: Env<'a>, mp4_info: Option<&DirectArchiveMp4Info>, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, mp4_info: Option<&DirectArchiveMp4Info>,`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 4630: `byterange_term`
Контекст: `free`.

Сигнатура: `fn byterange_term<'a>(env: Env<'a>, offset: u64, length: u64) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, offset: u64, length: u64`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4636: `metadata_term`
Контекст: `free`.

Сигнатура: `fn metadata_term<'a>(env: Env<'a>, metadata: Option<&IngestMetadata>) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, metadata: Option<&IngestMetadata>`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4659: `input_options_term`
Контекст: `free`.

Сигнатура: `fn input_options_term<'a>(env: Env<'a>, options: &[(String, String)]) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, options: &[(String, String)]`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4669: `packet_size_buckets_term`
Контекст: `free`.

Сигнатура: `fn packet_size_buckets_term<'a>( env: Env<'a>, buckets: &[AtomicU64; PACKET_SIZE_BUCKET_COUNT], ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, buckets: &[AtomicU64; PACKET_SIZE_BUCKET_COUNT],`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4682: `stream_metadata_term`
Контекст: `free`.

Сигнатура: `fn stream_metadata_term<'a>(env: Env<'a>, stream: &StreamMetadata) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, stream: &StreamMetadata`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4724: `nif_export_mp4`
Контекст: `free`.

Сигнатура: `fn nif_export_mp4<'a>(env: Env<'a>, input_url: String, output_path: String) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, input_url: String, output_path: String`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 4756: `nif_export_mp4_preview`
Контекст: `free`.

Сигнатура: `fn nif_export_mp4_preview<'a>( env: Env<'a>, input_url: String, output_path: String, duration_seconds: f64, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, input_url: String, output_path: String, duration_seconds: f64,`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 4799: `nif_export_fmp4_preview`
Контекст: `free`.

Сигнатура: `fn nif_export_fmp4_preview<'a>( env: Env<'a>, input_url: String, output_path: String, duration_seconds: f64, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, input_url: String, output_path: String, duration_seconds: f64,`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 4842: `nif_export_fmp4_concat`
Контекст: `free`.

Сигнатура: `fn nif_export_fmp4_concat<'a>( env: Env<'a>, input_paths: Vec<String>, output_path: String, frame_duration_seconds: f64, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, input_paths: Vec<String>, output_path: String, frame_duration_seconds: f64,`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 4863: `nif_export_fmp4_timelapse_transcode`
Контекст: `free`.

Сигнатура: `fn nif_export_fmp4_timelapse_transcode<'a>( env: Env<'a>, input_paths: Vec<String>, output_path: String, frame_duration_seconds: f64, max_width: u32, bit_rate: usize, crf: u8, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, input_paths: Vec<String>, output_path: String, frame_duration_seconds: f64, max_width: u32, bit_rate: usize, crf: u8,`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 4894: `nif_export_jpeg`
Контекст: `free`.

Сигнатура: `fn nif_export_jpeg<'a>( env: Env<'a>, input_url: String, output_path: String, target_width: u32, ) -> NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, input_url: String, output_path: String, target_width: u32,`.

Назначение: Rustler NIF entrypoint: принимает Elixir terms/resources, вызывает native реализацию и кодирует ответ обратно в BEAM.

### line 4914: `status`
Контекст: `free`.

Сигнатура: `fn status(resource: &IngestResource) -> IngestStatus`.

Параметры: `resource: &IngestResource`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4918: `shared_status`
Контекст: `free`.

Сигнатура: `fn shared_status(shared: &SharedState) -> IngestStatus`.

Параметры: `shared: &SharedState`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4926: `status_name`
Контекст: `free`.

Сигнатура: `fn status_name(status: IngestStatus) -> &'static str`.

Параметры: `status: IngestStatus`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4934: `register_ingest_thread`
Контекст: `free`.

Сигнатура: `fn register_ingest_thread(native_thread_id: i64, shared: &Arc<SharedState>)`.

Параметры: `native_thread_id: i64, shared: &Arc<SharedState>`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4944: `unregister_ingest_thread`
Контекст: `free`.

Сигнатура: `fn unregister_ingest_thread(native_thread_id: i64)`.

Параметры: `native_thread_id: i64`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4954: `ingest_thread_snapshots`
Контекст: `free`.

Сигнатура: `fn ingest_thread_snapshots() -> Vec<(i64, String, String, String)>`.

Параметры: `нет`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 4979: `request_ingest_thread_stop`
Контекст: `free`.

Сигнатура: `fn request_ingest_thread_stop(native_thread_id: i64) -> Result<(), String>`.

Параметры: `native_thread_id: i64`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5006: `stop_ingest_resource_thread`
Контекст: `free`.

Сигнатура: `fn stop_ingest_resource_thread( resource: &ResourceArc<IngestResource>, timeout: Duration, ) -> Result<(), String>`.

Параметры: `resource: &ResourceArc<IngestResource>, timeout: Duration,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5028: `wait_join`
Контекст: `free`.

Сигнатура: `fn wait_join(handle: thread::JoinHandle<()>, timeout: Duration) -> Option<thread::JoinHandle<()>>`.

Параметры: `handle: thread::JoinHandle<()>, timeout: Duration`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5048: `store_metadata`
Контекст: `free`.

Сигнатура: `fn store_metadata(shared: &Arc<SharedState>, metadata: IngestMetadata)`.

Параметры: `shared: &Arc<SharedState>, metadata: IngestMetadata`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5054: `input_metadata`
Контекст: `free`.

Сигнатура: `fn input_metadata(ictx: &format::context::Input) -> IngestMetadata`.

Параметры: `ictx: &format::context::Input`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5096: `codec_type_name`
Контекст: `free`.

Сигнатура: `fn codec_type_name(medium: media::Type) -> &'static str`.

Параметры: `medium: media::Type`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5107: `codec_profile_name`
Контекст: `free`.

Сигнатура: `fn codec_profile_name(codec_id: codec::Id, profile: i32) -> Option<String>`.

Параметры: `codec_id: codec::Id, profile: i32`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5127: `rational_string`
Контекст: `free`.

Сигнатура: `fn rational_string(value: Rational) -> Option<String>`.

Параметры: `value: Rational`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 5138: `positive_i64`
Контекст: `free`.

Сигнатура: `fn positive_i64(value: i64) -> Option<i64>`.

Параметры: `value: i64`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5146: `positive_u32`
Контекст: `free`.

Сигнатура: `fn positive_u32(value: i32) -> Option<u32>`.

Параметры: `value: i32`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5150: `audio_channels_from_parameters`
Контекст: `free`.

Сигнатура: `fn audio_channels_from_parameters(parameters: &codec::Parameters) -> Option<u8>`.

Параметры: `parameters: &codec::Parameters`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 5177: `input_watchdog_timed_out`
Контекст: `free`.

Сигнатура: `fn input_watchdog_timed_out(shared: &SharedState, now_ms: u64) -> bool`.

Параметры: `shared: &SharedState, now_ms: u64`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5194: `reset_input_watchdog`
Контекст: `free`.

Сигнатура: `fn reset_input_watchdog(shared: &SharedState)`.

Параметры: `shared: &SharedState`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5201: `input_watchdog_aborted`
Контекст: `free`.

Сигнатура: `fn input_watchdog_aborted(shared: &SharedState) -> bool`.

Параметры: `shared: &SharedState`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5205: `input_read_error_reason`
Контекст: `free`.

Сигнатура: `fn input_read_error_reason(shared: &SharedState, error: ffmpeg::Error) -> String`.

Параметры: `shared: &SharedState, error: ffmpeg::Error`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5213: `input_eof_reason`
Контекст: `free`.

Сигнатура: `fn input_eof_reason(config: &IngestConfig, shared: &SharedState) -> Option<String>`.

Параметры: `config: &IngestConfig, shared: &SharedState`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5223: `retry_hls_playlist_eof`
Контекст: `free`.

Сигнатура: `fn retry_hls_playlist_eof(config: &IngestConfig, shared: &SharedState) -> Result<bool, String>`.

Параметры: `config: &IngestConfig, shared: &SharedState`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5241: `read_input_packet`
Контекст: `free`.

Сигнатура: `fn read_input_packet( ictx: &mut format::context::Input, ) -> Result<Option<(usize, Packet)>, ffmpeg::Error>`.

Параметры: `ictx: &mut format::context::Input,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5253: `read_input_packet_with_stats`
Контекст: `free`.

Сигнатура: `fn read_input_packet_with_stats( ictx: &mut format::context::Input, stats: &IngestStats, ) -> Result<Option<(usize, Packet)>, ffmpeg::Error>`.

Параметры: `ictx: &mut format::context::Input, stats: &IngestStats,`.

Назначение: Metrics helper: обновляет atomic counters/maxima или собирает timing/stage accounting для Dashboard/API.

### line 5275: `configure_http_input_options`
Контекст: `free`.

Сигнатура: `fn configure_http_input_options(options: &mut Dictionary, hls_playlist: bool)`.

Параметры: `options: &mut Dictionary, hls_playlist: bool`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5298: `http_source`
Контекст: `free`.

Сигнатура: `fn http_source(source: &str) -> bool`.

Параметры: `source: &str`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5302: `hls_playlist_source`
Контекст: `free`.

Сигнатура: `fn hls_playlist_source(source: &str) -> bool`.

Параметры: `source: &str`.

Назначение: HLS/input helper: определяет HLS/audio compatibility или обслуживает переоткрытие HLS source для direct archive.

### line 5314: `static_jpeg_source_path`
Контекст: `free`.

Сигнатура: `fn static_jpeg_source_path(source: &str) -> Option<String>`.

Параметры: `source: &str`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5318: `static_image_live_source_path`
Контекст: `free`.

Сигнатура: `fn static_image_live_source_path(source: &str) -> Option<String>`.

Параметры: `source: &str`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 5322: `static_image_source_path`
Контекст: `free`.

Сигнатура: `fn static_image_source_path(source: &str, require_jpeg_suffix: bool) -> Option<String>`.

Параметры: `source: &str, require_jpeg_suffix: bool`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 5344: `input_open_timeout_ms_for_source`
Контекст: `free`.

Сигнатура: `fn input_open_timeout_ms_for_source(source: &str) -> u64`.

Параметры: `source: &str`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5352: `input_stall_timeout_ms_for_source`
Контекст: `free`.

Сигнатура: `fn input_stall_timeout_ms_for_source(source: &str) -> u64`.

Параметры: `source: &str`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5360: `rtsp_source`
Контекст: `free`.

Сигнатура: `fn rtsp_source(source: &str) -> bool`.

Параметры: `source: &str`.

Назначение: RTSP option helper: нормализует transport/input options для FFmpeg open/read path.

### line 5364: `local_tcp_listen_source`
Контекст: `free`.

Сигнатура: `fn local_tcp_listen_source(source: &str) -> bool`.

Параметры: `source: &str`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5379: `continuous_network_source`
Контекст: `free`.

Сигнатура: `fn continuous_network_source(config: &IngestConfig) -> bool`.

Параметры: `config: &IngestConfig`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5386: `source_has_scheme`
Контекст: `free`.

Сигнатура: `fn source_has_scheme(source: &str, scheme: &str) -> bool`.

Параметры: `source: &str, scheme: &str`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5392: `input_with_dictionary_interrupt`
Контекст: `free`.

Сигнатура: `fn input_with_dictionary_interrupt( source: &str, options: Dictionary, shared: &Arc<SharedState>, ) -> Result<format::context::Input, ffmpeg::Error>`.

Параметры: `source: &str, options: Dictionary, shared: &Arc<SharedState>,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5456: `input_options_for_config`
Контекст: `free`.

Сигнатура: `fn input_options_for_config(config: &IngestConfig) -> Dictionary<'_>`.

Параметры: `config: &IngestConfig`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5478: `input_options_snapshot_for_config`
Контекст: `free`.

Сигнатура: `fn input_options_snapshot_for_config(config: &IngestConfig) -> Vec<(String, String)>`.

Параметры: `config: &IngestConfig`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5492: `rtsp_input_option_pairs_for_config`
Контекст: `free`.

Сигнатура: `fn rtsp_input_option_pairs_for_config(config: &IngestConfig) -> Vec<(String, String)>`.

Параметры: `config: &IngestConfig`.

Назначение: RTSP option helper: нормализует transport/input options для FFmpeg open/read path.

### line 5507: `apply_rtsp_input_options_from_lookup`
Контекст: `free`.

Сигнатура: `fn apply_rtsp_input_options_from_lookup<F>(options: &mut Dictionary, lookup: F) where F: Fn(&str) -> Option<String>,`.

Параметры: `options: &mut Dictionary, lookup: F`.

Назначение: RTSP option helper: нормализует transport/input options для FFmpeg open/read path.

### line 5519: `append_rtsp_input_option_pairs_from_lookup`
Контекст: `free`.

Сигнатура: `fn append_rtsp_input_option_pairs_from_lookup<F>(options: &mut Vec<(String, String)>, lookup: F) where F: Fn(&str) -> Option<String>,`.

Параметры: `options: &mut Vec<(String, String)>, lookup: F`.

Назначение: RTSP option helper: нормализует transport/input options для FFmpeg open/read path.

### line 5533: `normalize_ffmpeg_option_value`
Контекст: `free`.

Сигнатура: `fn normalize_ffmpeg_option_value(value: &str) -> Option<String>`.

Параметры: `value: &str`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 5542: `open_ingest_input`
Контекст: `free`.

Сигнатура: `fn open_ingest_input( config: &IngestConfig, shared: &Arc<SharedState>, ) -> Result<format::context::Input, String>`.

Параметры: `config: &IngestConfig, shared: &Arc<SharedState>,`.

Назначение: Ingest loop helper: читает input packets, маппит streams, обновляет counters и передаёт данные в archive/live pipeline.

### line 5564: `run_ingest`
Контекст: `free`.

Сигнатура: `fn run_ingest(config: IngestConfig, shared: Arc<SharedState>) -> Result<(), String>`.

Параметры: `config: IngestConfig, shared: Arc<SharedState>`.

Назначение: Ingest loop helper: читает input packets, маппит streams, обновляет counters и передаёт данные в archive/live pipeline.

### line 5821: `probe_output_video_header_before_write`
Контекст: `free`.

Сигнатура: `fn probe_output_video_header_before_write( config: &IngestConfig, shared: &SharedState, ictx: &mut format::context::Input, input_stream_infos: &[InputStreamInfo], video_ist_index: usize, video_ost_index: usize, video_codec_id: codec::Id, octx: &mut format::context::Output, preheader_packets: &mut Vec<BufferedPacket>, ) -> Result<(), String>`.

Параметры: `config: &IngestConfig, shared: &SharedState, ictx: &mut format::context::Input, input_stream_infos: &[InputStreamInfo], video_ist_index: usize, video_ost_index: usize, video_codec_id: codec::Id, octx: &mut format::context::Output, preheader_packets: &mut Vec<BufferedPacket>,`.

Назначение: Stream/header probe helper: проверяет готовность codec parameters, extradata и output templates перед fMP4 header/write.

### line 5929: `run_static_image_archive`
Контекст: `free`.

Сигнатура: `fn run_static_image_archive( config: IngestConfig, shared: Arc<SharedState>, image_path: String, ) -> Result<(), String>`.

Параметры: `config: IngestConfig, shared: Arc<SharedState>, image_path: String,`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 5963: `run_static_image_live`
Контекст: `free`.

Сигнатура: `fn run_static_image_live( _config: IngestConfig, shared: Arc<SharedState>, image_path: String, ) -> Result<(), String>`.

Параметры: `_config: IngestConfig, shared: Arc<SharedState>, image_path: String,`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 5981: `static_image_segment_duration`
Контекст: `free`.

Сигнатура: `fn static_image_segment_duration(configured_seconds: f64) -> Duration`.

Параметры: `configured_seconds: f64`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 5989: `static_image_segment_duration_ms`
Контекст: `free`.

Сигнатура: `fn static_image_segment_duration_ms(segment_duration: Duration) -> i64`.

Параметры: `segment_duration: Duration`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 5993: `static_image_frame_plan`
Контекст: `free`.

Сигнатура: `fn static_image_frame_plan(segment_duration: Duration) -> Vec<(i64, i64)>`.

Параметры: `segment_duration: Duration`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 6018: `sleep_until_or_stopped`
Контекст: `free`.

Сигнатура: `fn sleep_until_or_stopped(shared: &SharedState, deadline: Instant) -> bool`.

Параметры: `shared: &SharedState, deadline: Instant`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 6031: `write_static_image_segment`
Контекст: `free`.

Сигнатура: `fn write_static_image_segment( config: &IngestConfig, shared: &Arc<SharedState>, frame: &frame::Video, segment_duration: Duration, base_decode_time_ms: i64, fragment_sequence_number: u32, ) -> Result<u32, String>`.

Параметры: `config: &IngestConfig, shared: &Arc<SharedState>, frame: &frame::Video, segment_duration: Duration, base_decode_time_ms: i64, fragment_sequence_number: u32,`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 6102: `build_static_image_fmp4_segment`
Контекст: `free`.

Сигнатура: `fn build_static_image_fmp4_segment( camera_name: &str, source: &str, segment_duration_seconds: f64, base_decode_time_ms: i64, fragment_sequence_number: u32, ) -> Result<Vec<u8>, String>`.

Параметры: `camera_name: &str, source: &str, segment_duration_seconds: f64, base_decode_time_ms: i64, fragment_sequence_number: u32,`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 6174: `static_image_temp_path`
Контекст: `free`.

Сигнатура: `fn static_image_temp_path(camera_name: &str, suffix: &str) -> String`.

Параметры: `camera_name: &str, suffix: &str`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 6188: `safe_temp_component`
Контекст: `free`.

Сигнатура: `fn safe_temp_component(value: &str) -> String`.

Параметры: `value: &str`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 6208: `write_static_image_segment_file`
Контекст: `free`.

Сигнатура: `fn write_static_image_segment_file( tmp_path: &str, camera_name: &str, frame: &frame::Video, segment_duration: Duration, base_decode_time_ms: i64, stats: &IngestStats, broadcast_webrtc: bool, ) -> Result<i64, String>`.

Параметры: `tmp_path: &str, camera_name: &str, frame: &frame::Video, segment_duration: Duration, base_decode_time_ms: i64, stats: &IngestStats, broadcast_webrtc: bool,`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 6346: `drain_static_image_encoder_packets`
Контекст: `free`.

Сигнатура: `fn drain_static_image_encoder_packets( encoder: &mut ffmpeg::codec::encoder::video::Encoder, octx: &mut format::context::Output, output_time_base: Rational, duration_ms: i64, packet_time_ms: i64, camera_name: &str, h264_parameter_sets: &[Vec<u8>], stats: &IngestStats, broadcast_webrtc: bool, ) -> Result<usize, String>`.

Параметры: `encoder: &mut ffmpeg::codec::encoder::video::Encoder, octx: &mut format::context::Output, output_time_base: Rational, duration_ms: i64, packet_time_ms: i64, camera_name: &str, h264_parameter_sets: &[Vec<u8>], stats: &IngestStats, broadcast_webrtc: bool,`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 6399: `maybe_broadcast_static_image_webrtc_sample`
Контекст: `free`.

Сигнатура: `fn maybe_broadcast_static_image_webrtc_sample( camera_name: &str, stats: &IngestStats, packet: &ffmpeg::Packet, duration_ms: i64, h264_parameter_sets: &[Vec<u8>], )`.

Параметры: `camera_name: &str, stats: &IngestStats, packet: &ffmpeg::Packet, duration_ms: i64, h264_parameter_sets: &[Vec<u8>],`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 6430: `static_image_webrtc_samples`
Контекст: `free`.

Сигнатура: `fn static_image_webrtc_samples(source: &str) -> Result<Vec<webrtc_live::WebrtcSample>, String>`.

Параметры: `source: &str`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 6437: `encode_static_image_webrtc_samples`
Контекст: `free`.

Сигнатура: `fn encode_static_image_webrtc_samples( frame: &frame::Video, sample_duration: Duration, ) -> Result<Vec<webrtc_live::WebrtcSample>, String>`.

Параметры: `frame: &frame::Video, sample_duration: Duration,`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 6518: `drain_static_image_webrtc_encoder_packets`
Контекст: `free`.

Сигнатура: `fn drain_static_image_webrtc_encoder_packets( encoder: &mut ffmpeg::codec::encoder::video::Encoder, duration_ms: i64, packet_time_ms: i64, h264_parameter_sets: &[Vec<u8>], samples: &mut Vec<webrtc_live::WebrtcSample>, ) -> Result<(), String>`.

Параметры: `encoder: &mut ffmpeg::codec::encoder::video::Encoder, duration_ms: i64, packet_time_ms: i64, h264_parameter_sets: &[Vec<u8>], samples: &mut Vec<webrtc_live::WebrtcSample>,`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 6558: `spawn_static_image_webrtc_sender`
Контекст: `free`.

Сигнатура: `fn spawn_static_image_webrtc_sender( camera_name: String, session_id: String, samples: Vec<webrtc_live::WebrtcSample>, ) -> Result<(), String>`.

Параметры: `camera_name: String, session_id: String, samples: Vec<webrtc_live::WebrtcSample>,`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 6612: `decode_static_jpeg_frame`
Контекст: `free`.

Сигнатура: `fn decode_static_jpeg_frame(input_path: &str) -> Result<frame::Video, String>`.

Параметры: `input_path: &str`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 6653: `receive_static_image_frame`
Контекст: `free`.

Сигнатура: `fn receive_static_image_frame( decoder: &mut ffmpeg::decoder::Video, ) -> Result<Option<frame::Video>, String>`.

Параметры: `decoder: &mut ffmpeg::decoder::Video,`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 6670: `convert_static_image_frame`
Контекст: `free`.

Сигнатура: `fn convert_static_image_frame(decoded: &frame::Video) -> Result<frame::Video, String>`.

Параметры: `decoded: &frame::Video`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 6704: `static_image_video_dimensions`
Контекст: `free`.

Сигнатура: `fn static_image_video_dimensions( input_width: u32, input_height: u32, ) -> Result<(u32, u32), String>`.

Параметры: `input_width: u32, input_height: u32,`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 6718: `even_video_dimension`
Контекст: `free`.

Сигнатура: `fn even_video_dimension(value: u32) -> u32`.

Параметры: `value: u32`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 6727: `store_static_image_metadata`
Контекст: `free`.

Сигнатура: `fn store_static_image_metadata(shared: &Arc<SharedState>, frame: &frame::Video)`.

Параметры: `shared: &Arc<SharedState>, frame: &frame::Video`.

Назначение: Static image ingest helper: превращает JPEG/static source в fMP4/WebRTC samples и обслуживает synthetic archive/live режим.

### line 6749: `run_archive_fmp4_direct`
Контекст: `free`.

Сигнатура: `fn run_archive_fmp4_direct( config: IngestConfig, shared: Arc<SharedState>, mut ictx: format::context::Input, ) -> Result<(), String>`.

Параметры: `config: IngestConfig, shared: Arc<SharedState>, mut ictx: format::context::Input,`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 7008: `run_archive_fmp4_discard`
Контекст: `free`.

Сигнатура: `fn run_archive_fmp4_discard( config: IngestConfig, shared: Arc<SharedState>, mut ictx: format::context::Input, ) -> Result<(), String>`.

Параметры: `config: IngestConfig, shared: Arc<SharedState>, mut ictx: format::context::Input,`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 7169: `reopen_hls_discard_input`
Контекст: `free`.

Сигнатура: `fn reopen_hls_discard_input( config: &IngestConfig, shared: &Arc<SharedState>, ist_time_bases: &mut [Rational], generated_durations: &mut [i64], ) -> Result<format::context::Input, String>`.

Параметры: `config: &IngestConfig, shared: &Arc<SharedState>, ist_time_bases: &mut [Rational], generated_durations: &mut [i64],`.

Назначение: HLS/input helper: определяет HLS/audio compatibility или обслуживает переоткрытие HLS source для direct archive.

### line 7189: `reopen_hls_direct_archive_input`
Контекст: `free`.

Сигнатура: `fn reopen_hls_direct_archive_input( config: &IngestConfig, shared: &Arc<SharedState>, segment: &mut Option<DirectArchiveSegment>, input_stream_infos: &[InputStreamInfo], ist_time_bases: &mut [Rational], generated_durations: &mut [i64], timeline_state: &mut DirectArchiveTimelineState, ) -> Result<format::context::Input, String>`.

Параметры: `config: &IngestConfig, shared: &Arc<SharedState>, segment: &mut Option<DirectArchiveSegment>, input_stream_infos: &[InputStreamInfo], ist_time_bases: &mut [Rational], generated_durations: &mut [i64], timeline_state: &mut DirectArchiveTimelineState,`.

Назначение: HLS/input helper: определяет HLS/audio compatibility или обслуживает переоткрытие HLS source для direct archive.

### line 7220: `hls_direct_archive_segment_stale`
Контекст: `free`.

Сигнатура: `fn hls_direct_archive_segment_stale( config: &IngestConfig, segment: Option<&DirectArchiveSegment>, ) -> bool`.

Параметры: `config: &IngestConfig, segment: Option<&DirectArchiveSegment>,`.

Назначение: HLS/input helper: определяет HLS/audio compatibility или обслуживает переоткрытие HLS source для direct archive.

### line 7236: `input_stream_infos`
Контекст: `free`.

Сигнатура: `fn input_stream_infos(ictx: &format::context::Input) -> Vec<InputStreamInfo>`.

Параметры: `ictx: &format::context::Input`.

Назначение: Ingest loop helper: читает input packets, маппит streams, обновляет counters и передаёт данные в archive/live pipeline.

### line 7242: `input_stream_info`
Контекст: `free`.

Сигнатура: `fn input_stream_info(stream: &ffmpeg::format::stream::Stream<'_>) -> InputStreamInfo`.

Параметры: `stream: &ffmpeg::format::stream::Stream<'_>`.

Назначение: Ingest loop helper: читает input packets, маппит streams, обновляет counters и передаёт данные в archive/live pipeline.

### line 7267: `refresh_reopened_input_stream_timings`
Контекст: `free`.

Сигнатура: `fn refresh_reopened_input_stream_timings( ictx: &format::context::Input, expected_infos: &[InputStreamInfo], ist_time_bases: &mut [Rational], generated_durations: &mut [i64], ) -> Result<(), String>`.

Параметры: `ictx: &format::context::Input, expected_infos: &[InputStreamInfo], ist_time_bases: &mut [Rational], generated_durations: &mut [i64],`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 7314: `codec_parameters_dimensions`
Контекст: `free`.

Сигнатура: `fn codec_parameters_dimensions(parameters: &codec::Parameters) -> (Option<u32>, Option<u32>)`.

Параметры: `parameters: &codec::Parameters`.

Назначение: Stream/header probe helper: проверяет готовность codec parameters, extradata и output templates перед fMP4 header/write.

### line 7329: `codec_parameters_extradata_size`
Контекст: `free`.

Сигнатура: `fn codec_parameters_extradata_size(parameters: &codec::Parameters) -> usize`.

Параметры: `parameters: &codec::Parameters`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 7341: `codec_parameters_ready_for_fmp4_header`
Контекст: `free`.

Сигнатура: `fn codec_parameters_ready_for_fmp4_header( parameters: &codec::Parameters, codec_id: codec::Id, ) -> bool`.

Параметры: `parameters: &codec::Parameters, codec_id: codec::Id,`.

Назначение: Stream/header probe helper: проверяет готовность codec parameters, extradata и output templates перед fMP4 header/write.

### line 7355: `codec_parameters_header_diagnostic`
Контекст: `free`.

Сигнатура: `fn codec_parameters_header_diagnostic( parameters: &codec::Parameters, codec_id: codec::Id, ) -> String`.

Параметры: `parameters: &codec::Parameters, codec_id: codec::Id,`.

Назначение: Stream/header probe helper: проверяет готовность codec parameters, extradata и output templates перед fMP4 header/write.

### line 7374: `codec_parameters_hevc_extradata_needs_packet_repair`
Контекст: `free`.

Сигнатура: `fn codec_parameters_hevc_extradata_needs_packet_repair(parameters: &codec::Parameters) -> bool`.

Параметры: `parameters: &codec::Parameters`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 7393: `output_stream_parameters`
Контекст: `free`.

Сигнатура: `fn output_stream_parameters( octx: &format::context::Output, output_stream_index: usize, ) -> Result<codec::Parameters, String>`.

Параметры: `octx: &format::context::Output, output_stream_index: usize,`.

Назначение: Stream/header probe helper: проверяет готовность codec parameters, extradata и output templates перед fMP4 header/write.

### line 7402: `output_stream_ready_for_fmp4_header`
Контекст: `free`.

Сигнатура: `fn output_stream_ready_for_fmp4_header( octx: &format::context::Output, output_stream_index: usize, codec_id: codec::Id, ) -> Result<bool, String>`.

Параметры: `octx: &format::context::Output, output_stream_index: usize, codec_id: codec::Id,`.

Назначение: Stream/header probe helper: проверяет готовность codec parameters, extradata и output templates перед fMP4 header/write.

### line 7415: `output_stream_needs_video_header_probe`
Контекст: `free`.

Сигнатура: `fn output_stream_needs_video_header_probe( octx: &format::context::Output, output_stream_index: usize, codec_id: codec::Id, ) -> Result<bool, String>`.

Параметры: `octx: &format::context::Output, output_stream_index: usize, codec_id: codec::Id,`.

Назначение: Stream/header probe helper: проверяет готовность codec parameters, extradata и output templates перед fMP4 header/write.

### line 7427: `apply_output_stream_parameters`
Контекст: `free`.

Сигнатура: `fn apply_output_stream_parameters( octx: &mut format::context::Output, output_stream_index: usize, codec_id: codec::Id, parameters: codec::Parameters, ) -> Result<(), String>`.

Параметры: `octx: &mut format::context::Output, output_stream_index: usize, codec_id: codec::Id, parameters: codec::Parameters,`.

Назначение: Stream/header probe helper: проверяет готовность codec parameters, extradata и output templates перед fMP4 header/write.

### line 7442: `probe_output_aac_header_before_write`
Контекст: `free`.

Сигнатура: `fn probe_output_aac_header_before_write( config: &IngestConfig, shared: &SharedState, ictx: &mut format::context::Input, input_stream_infos: &[InputStreamInfo], stream_mapping: &[i32], octx: &mut format::context::Output, preheader_packets: &mut Vec<BufferedPacket>, ) -> Result<(), String>`.

Параметры: `config: &IngestConfig, shared: &SharedState, ictx: &mut format::context::Input, input_stream_infos: &[InputStreamInfo], stream_mapping: &[i32], octx: &mut format::context::Output, preheader_packets: &mut Vec<BufferedPacket>,`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 7537: `output_aac_headers_ready`
Контекст: `free`.

Сигнатура: `fn output_aac_headers_ready( input_stream_infos: &[InputStreamInfo], stream_mapping: &[i32], octx: &format::context::Output, ) -> Result<bool, String>`.

Параметры: `input_stream_infos: &[InputStreamInfo], stream_mapping: &[i32], octx: &format::context::Output,`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 7561: `maybe_repair_output_aac_header_from_packet`
Контекст: `free`.

Сигнатура: `fn maybe_repair_output_aac_header_from_packet( input_stream_infos: &[InputStreamInfo], stream_mapping: &[i32], octx: &mut format::context::Output, ist_index: usize, packet: &ffmpeg::Packet, ) -> Result<bool, String>`.

Параметры: `input_stream_infos: &[InputStreamInfo], stream_mapping: &[i32], octx: &mut format::context::Output, ist_index: usize, packet: &ffmpeg::Packet,`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 7602: `output_template_ready_for_fmp4_header`
Контекст: `free`.

Сигнатура: `fn output_template_ready_for_fmp4_header(template: &OutputStreamTemplate) -> bool`.

Параметры: `template: &OutputStreamTemplate`.

Назначение: Stream/header probe helper: проверяет готовность codec parameters, extradata и output templates перед fMP4 header/write.

### line 7607: `output_template_ready_for_direct_archive_header`
Контекст: `free`.

Сигнатура: `fn output_template_ready_for_direct_archive_header(template: &OutputStreamTemplate) -> bool`.

Параметры: `template: &OutputStreamTemplate`.

Назначение: Stream/header probe helper: проверяет готовность codec parameters, extradata и output templates перед fMP4 header/write.

### line 7613: `output_templates_ready_for_direct_archive_header`
Контекст: `free`.

Сигнатура: `fn output_templates_ready_for_direct_archive_header( output_templates: &[OutputStreamTemplate], ) -> bool`.

Параметры: `output_templates: &[OutputStreamTemplate],`.

Назначение: Stream/header probe helper: проверяет готовность codec parameters, extradata и output templates перед fMP4 header/write.

### line 7621: `output_template_needs_video_header_probe`
Контекст: `free`.

Сигнатура: `fn output_template_needs_video_header_probe(template: &OutputStreamTemplate) -> bool`.

Параметры: `template: &OutputStreamTemplate`.

Назначение: Stream/header probe helper: проверяет готовность codec parameters, extradata и output templates перед fMP4 header/write.

### line 7625: `maybe_open_video_header_decoder`
Контекст: `free`.

Сигнатура: `fn maybe_open_video_header_decoder( parameters: &codec::Parameters, ) -> Option<ffmpeg::decoder::Video>`.

Параметры: `parameters: &codec::Parameters,`.

Назначение: Stream/header probe helper: проверяет готовность codec parameters, extradata и output templates перед fMP4 header/write.

### line 7639: `probe_video_header_parameters_from_packet`
Контекст: `free`.

Сигнатура: `fn probe_video_header_parameters_from_packet( parameters: &mut codec::Parameters, codec_id: codec::Id, packet: &ffmpeg::Packet, extractor: &mut Option<BitstreamFilter>, decoder: &mut Option<ffmpeg::decoder::Video>, ) -> Result<bool, String>`.

Параметры: `parameters: &mut codec::Parameters, codec_id: codec::Id, packet: &ffmpeg::Packet, extractor: &mut Option<BitstreamFilter>, decoder: &mut Option<ffmpeg::decoder::Video>,`.

Назначение: Stream/header probe helper: проверяет готовность codec parameters, extradata и output templates перед fMP4 header/write.

### line 7706: `receive_video_header_probe_parameters`
Контекст: `free`.

Сигнатура: `fn receive_video_header_probe_parameters( decoder: &mut ffmpeg::decoder::Video, ) -> Result<Option<codec::Parameters>, String>`.

Параметры: `decoder: &mut ffmpeg::decoder::Video,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 7747: `merge_video_parameters_from_candidate`
Контекст: `free`.

Сигнатура: `fn merge_video_parameters_from_candidate( target: &mut codec::Parameters, candidate: &codec::Parameters, ) -> Result<bool, String>`.

Параметры: `target: &mut codec::Parameters, candidate: &codec::Parameters,`.

Назначение: Stream/header probe helper: проверяет готовность codec parameters, extradata и output templates перед fMP4 header/write.

### line 7818: `merge_codec_extradata_from_candidate`
Контекст: `free`.

Сигнатура: `fn merge_codec_extradata_from_candidate( target: &mut codec::Parameters, candidate: &codec::Parameters, ) -> Result<bool, String>`.

Параметры: `target: &mut codec::Parameters, candidate: &codec::Parameters,`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 7845: `output_stream_templates`
Контекст: `free`.

Сигнатура: `fn output_stream_templates( ictx: &format::context::Input, stream_mapping: &[i32], bitstream_filters: &[Option<BitstreamFilter>], audio_transcoders: &[Option<AudioAacTranscoder>], ) -> Result<Vec<OutputStreamTemplate>, String>`.

Параметры: `ictx: &format::context::Input, stream_mapping: &[i32], bitstream_filters: &[Option<BitstreamFilter>], audio_transcoders: &[Option<AudioAacTranscoder>],`.

Назначение: Stream/header probe helper: проверяет готовность codec parameters, extradata и output templates перед fMP4 header/write.

### line 7892: `copied_audio_output_time_base`
Контекст: `free`.

Сигнатура: `fn copied_audio_output_time_base( medium: media::Type, codec_id: codec::Id, parameters: &codec::Parameters, ) -> Option<Rational>`.

Параметры: `medium: media::Type, codec_id: codec::Id, parameters: &codec::Parameters,`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 7907: `process_direct_archive_packet`
Контекст: `free`.

Сигнатура: `fn process_direct_archive_packet( config: &IngestConfig, shared: &SharedState, input_stream_infos: &[InputStreamInfo], ist_index: usize, mut packet: ffmpeg::Packet, ist_time_bases: &[Rational], generated_durations: &[i64], generated_next_dts: &mut [Option<i64>], stream_mapping: &[i32], bitstream_filters: &mut [Option<BitstreamFilter>], audio_transcoders: &mut [Option<AudioAacTranscoder>], output_templates: &mut [OutputStreamTemplate], timestamp_states: &mut [TimestampState], timeline_state: &mut DirectArchiveTimelineState, segment: &mut Option<DirectArchiveSegment>, ) -> Result<(), String>`.

Параметры: `config: &IngestConfig, shared: &SharedState, input_stream_infos: &[InputStreamInfo], ist_index: usize, mut packet: ffmpeg::Packet, ist_time_bases: &[Rational], generated_durations: &[i64], generated_next_dts: &mut [Option<i64>], stream_mapping: &[i32], bitstream_filters: &mut [Option<BitstreamFilter>], audio_transcoders: &mut [Option<AudioAacTranscoder>], output_templates: &mut [OutputStreamTemplate], timestamp_states: &mut [TimestampState], timeline_state: &mut DirectArchiveTimelineState, segment: &mut Option<DirectArchiveSegment>,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 8066: `flush_direct_archive_audio_transcoders`
Контекст: `free`.

Сигнатура: `fn flush_direct_archive_audio_transcoders( config: &IngestConfig, shared: &SharedState, input_stream_infos: &[InputStreamInfo], stream_mapping: &[i32], audio_transcoders: &mut [Option<AudioAacTranscoder>], output_templates: &mut [OutputStreamTemplate], timestamp_states: &mut [TimestampState], timeline_state: &mut DirectArchiveTimelineState, segment: &mut Option<DirectArchiveSegment>, ) -> Result<(), String>`.

Параметры: `config: &IngestConfig, shared: &SharedState, input_stream_infos: &[InputStreamInfo], stream_mapping: &[i32], audio_transcoders: &mut [Option<AudioAacTranscoder>], output_templates: &mut [OutputStreamTemplate], timestamp_states: &mut [TimestampState], timeline_state: &mut DirectArchiveTimelineState, segment: &mut Option<DirectArchiveSegment>,`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 8117: `write_direct_archive_packet`
Контекст: `free`.

Сигнатура: `fn write_direct_archive_packet( config: &IngestConfig, shared: &SharedState, info: &InputStreamInfo, ist_index: usize, mapped: usize, packet: ffmpeg::Packet, ist_time_bases: &[Rational], generated_durations: &[i64], output_templates: &mut [OutputStreamTemplate], timestamp_states: &mut [TimestampState], timeline_state: &mut DirectArchiveTimelineState, segment: &mut Option<DirectArchiveSegment>, ) -> Result<(), String>`.

Параметры: `config: &IngestConfig, shared: &SharedState, info: &InputStreamInfo, ist_index: usize, mapped: usize, packet: ffmpeg::Packet, ist_time_bases: &[Rational], generated_durations: &[i64], output_templates: &mut [OutputStreamTemplate], timestamp_states: &mut [TimestampState], timeline_state: &mut DirectArchiveTimelineState, segment: &mut Option<DirectArchiveSegment>,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 8147: `write_direct_archive_packet_with_time_base`
Контекст: `free`.

Сигнатура: `fn write_direct_archive_packet_with_time_base( config: &IngestConfig, shared: &SharedState, info: &InputStreamInfo, mapped: usize, mut packet: ffmpeg::Packet, input_time_base: Rational, generated_duration: i64, output_templates: &mut [OutputStreamTemplate], timestamp_states: &mut [TimestampState], timeline_state: &mut DirectArchiveTimelineState, segment: &mut Option<DirectArchiveSegment>, ) -> Result<(), String>`.

Параметры: `config: &IngestConfig, shared: &SharedState, info: &InputStreamInfo, mapped: usize, mut packet: ffmpeg::Packet, input_time_base: Rational, generated_duration: i64, output_templates: &mut [OutputStreamTemplate], timestamp_states: &mut [TimestampState], timeline_state: &mut DirectArchiveTimelineState, segment: &mut Option<DirectArchiveSegment>,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 8401: `repair_direct_archive_aac_template_from_packet`
Контекст: `free`.

Сигнатура: `fn repair_direct_archive_aac_template_from_packet( info: &InputStreamInfo, mapped: usize, packet: &ffmpeg::Packet, output_templates: &mut [OutputStreamTemplate], ) -> Result<bool, String>`.

Параметры: `info: &InputStreamInfo, mapped: usize, packet: &ffmpeg::Packet, output_templates: &mut [OutputStreamTemplate],`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 8438: `process_discard_archive_packet`
Контекст: `free`.

Сигнатура: `fn process_discard_archive_packet( config: &IngestConfig, shared: &SharedState, info: &InputStreamInfo, ist_index: usize, mut packet: ffmpeg::Packet, ist_time_bases: &[Rational], generated_durations: &[i64], generated_next_dts: &mut [Option<i64>], stream_mapping: &[i32], timestamp_states: &mut [TimestampState], ) -> Result<(), String>`.

Параметры: `config: &IngestConfig, shared: &SharedState, info: &InputStreamInfo, ist_index: usize, mut packet: ffmpeg::Packet, ist_time_bases: &[Rational], generated_durations: &[i64], generated_next_dts: &mut [Option<i64>], stream_mapping: &[i32], timestamp_states: &mut [TimestampState],`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 8503: `repair_direct_archive_aac_templates_from_stream_info`
Контекст: `free`.

Сигнатура: `fn repair_direct_archive_aac_templates_from_stream_info( input_stream_infos: &[InputStreamInfo], stream_mapping: &[i32], output_templates: &mut [OutputStreamTemplate], ) -> Result<(), String>`.

Параметры: `input_stream_infos: &[InputStreamInfo], stream_mapping: &[i32], output_templates: &mut [OutputStreamTemplate],`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 8523: `repair_direct_archive_aac_template_from_stream_info`
Контекст: `free`.

Сигнатура: `fn repair_direct_archive_aac_template_from_stream_info( info: &InputStreamInfo, mapped: usize, output_templates: &mut [OutputStreamTemplate], ) -> Result<bool, String>`.

Параметры: `info: &InputStreamInfo, mapped: usize, output_templates: &mut [OutputStreamTemplate],`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 8556: `repair_direct_archive_aac_template_from_filter`
Контекст: `free`.

Сигнатура: `fn repair_direct_archive_aac_template_from_filter( info: &InputStreamInfo, mapped: usize, filter: &BitstreamFilter, output_templates: &mut [OutputStreamTemplate], ) -> Result<bool, String>`.

Параметры: `info: &InputStreamInfo, mapped: usize, filter: &BitstreamFilter, output_templates: &mut [OutputStreamTemplate],`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 8596: `repair_direct_archive_video_template_from_keyframe`
Контекст: `free`.

Сигнатура: `fn repair_direct_archive_video_template_from_keyframe( info: &InputStreamInfo, mapped: usize, packet: &ffmpeg::Packet, input_time_base: Rational, output_templates: &mut [OutputStreamTemplate], ) -> Result<bool, String>`.

Параметры: `info: &InputStreamInfo, mapped: usize, packet: &ffmpeg::Packet, input_time_base: Rational, output_templates: &mut [OutputStreamTemplate],`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 8629: `should_rotate_direct_archive_segment`
Контекст: `free`.

Сигнатура: `fn should_rotate_direct_archive_segment( config: &IngestConfig, info: &InputStreamInfo, packet: &ffmpeg::Packet, segment: Option<&DirectArchiveSegment>, ) -> bool`.

Параметры: `config: &IngestConfig, info: &InputStreamInfo, packet: &ffmpeg::Packet, segment: Option<&DirectArchiveSegment>,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 8644: `open_direct_archive_segment`
Контекст: `free`.

Сигнатура: `fn open_direct_archive_segment( config: &IngestConfig, shared: &SharedState, output_templates: &[OutputStreamTemplate], hevc_repair_packet: Option<(usize, &[u8])>, mux_mode: DirectArchiveMuxMode, ) -> Result<DirectArchiveSegment, String>`.

Параметры: `config: &IngestConfig, shared: &SharedState, output_templates: &[OutputStreamTemplate], hevc_repair_packet: Option<(usize, &[u8])>, mux_mode: DirectArchiveMuxMode,`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 8756: `close_direct_archive_segment`
Контекст: `free`.

Сигнатура: `fn close_direct_archive_segment( config: &IngestConfig, shared: &SharedState, mut segment: DirectArchiveSegment, timeline_state: &mut DirectArchiveTimelineState, ) -> Result<(), String>`.

Параметры: `config: &IngestConfig, shared: &SharedState, mut segment: DirectArchiveSegment, timeline_state: &mut DirectArchiveTimelineState,`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 8939: `should_discard_direct_archive_segment`
Контекст: `free`.

Сигнатура: `fn should_discard_direct_archive_segment(shared: &SharedState) -> bool`.

Параметры: `shared: &SharedState`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 8943: `direct_archive_video_timeline_has_caps`
Контекст: `free`.

Сигнатура: `fn direct_archive_video_timeline_has_caps(max_sample_durations: &[Option<i64>]) -> bool`.

Параметры: `max_sample_durations: &[Option<i64>]`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 8947: `direct_archive_video_timeline_repair_needed`
Контекст: `free`.

Сигнатура: `fn direct_archive_video_timeline_repair_needed( mode: DirectArchiveVideoTimelineRepairMode, max_sample_durations: &[Option<i64>], repair_observed: bool, ) -> bool`.

Параметры: `mode: DirectArchiveVideoTimelineRepairMode, max_sample_durations: &[Option<i64>], repair_observed: bool,`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 8961: `native_io_gateway_archive_commit_bytes`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_archive_commit_bytes() -> usize`.

Параметры: `нет`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 8965: `discard_direct_archive_segment`
Контекст: `free`.

Сигнатура: `fn discard_direct_archive_segment(segment: DirectArchiveSegment)`.

Параметры: `segment: DirectArchiveSegment`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 8971: `update_direct_archive_duration`
Контекст: `free`.

Сигнатура: `fn update_direct_archive_duration( segment: &mut DirectArchiveSegment, stream_index: usize, packet: &ffmpeg::Packet, time_base: Rational, )`.

Параметры: `segment: &mut DirectArchiveSegment, stream_index: usize, packet: &ffmpeg::Packet, time_base: Rational,`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 8991: `direct_archive_packet_elapsed_seconds`
Контекст: `free`.

Сигнатура: `fn direct_archive_packet_elapsed_seconds( stream_start_ticks: &mut [Option<i64>], stream_index: usize, packet: &ffmpeg::Packet, time_base: Rational, ) -> Option<f64>`.

Параметры: `stream_start_ticks: &mut [Option<i64>], stream_index: usize, packet: &ffmpeg::Packet, time_base: Rational,`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 9014: `patch_direct_archive_tfdt`
Контекст: `free`.

Сигнатура: `fn patch_direct_archive_tfdt( path: &str, stream_start_ticks: &[Option<i64>], ) -> Result<DirectArchiveMp4Info, String>`.

Параметры: `path: &str, stream_start_ticks: &[Option<i64>],`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 9021: `patch_direct_archive_tfdt_inner`
Контекст: `free`.

Сигнатура: `fn patch_direct_archive_tfdt_inner( path: &str, stream_start_ticks: &[Option<i64>], advise_dontneed: bool, ) -> Result<DirectArchiveMp4Info, String>`.

Параметры: `path: &str, stream_start_ticks: &[Option<i64>], advise_dontneed: bool,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 9049: `patch_direct_archive_continuous_timeline_inner`
Контекст: `free`.

Сигнатура: `fn patch_direct_archive_continuous_timeline_inner( path: &str, state: &mut DirectArchiveTimelineState, advise_dontneed: bool, ) -> Result<DirectArchiveMp4Info, String>`.

Параметры: `path: &str, state: &mut DirectArchiveTimelineState, advise_dontneed: bool,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 9077: `patch_mp4_continuous_timeline_range`
Контекст: `free`.

Сигнатура: `fn patch_mp4_continuous_timeline_range( file: &mut fs::File, start: u64, end: u64, state: &mut DirectArchiveTimelineState, ) -> Result<DirectArchiveMp4Info, String>`.

Параметры: `file: &mut fs::File, start: u64, end: u64, state: &mut DirectArchiveTimelineState,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 9151: `patch_moof_continuous_tfdt`
Контекст: `free`.

Сигнатура: `fn patch_moof_continuous_tfdt( file: &mut fs::File, start: u64, end: u64, state: &DirectArchiveTimelineState, first_file_tfdt_by_stream: &mut Vec<Option<u64>>, file_base_by_stream: &mut Vec<Option<u64>>, next_decode_time_by_stream: &mut Vec<Option<u64>>, ) -> Result<Option<u64>, String>`.

Параметры: `file: &mut fs::File, start: u64, end: u64, state: &DirectArchiveTimelineState, first_file_tfdt_by_stream: &mut Vec<Option<u64>>, file_base_by_stream: &mut Vec<Option<u64>>, next_decode_time_by_stream: &mut Vec<Option<u64>>,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 9198: `patch_traf_continuous_tfdt`
Контекст: `free`.

Сигнатура: `fn patch_traf_continuous_tfdt( file: &mut fs::File, start: u64, end: u64, traf_index: usize, state: &DirectArchiveTimelineState, first_file_tfdt_by_stream: &mut Vec<Option<u64>>, file_base_by_stream: &mut Vec<Option<u64>>, next_decode_time_by_stream: &mut Vec<Option<u64>>, ) -> Result<Option<u64>, String>`.

Параметры: `file: &mut fs::File, start: u64, end: u64, traf_index: usize, state: &DirectArchiveTimelineState, first_file_tfdt_by_stream: &mut Vec<Option<u64>>, file_base_by_stream: &mut Vec<Option<u64>>, next_decode_time_by_stream: &mut Vec<Option<u64>>,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 9283: `align_next_decode_times_to_common_duration`
Контекст: `free`.

Сигнатура: `fn align_next_decode_times_to_common_duration( file_base_by_stream: &[Option<u64>], track_timescale_by_stream: &[Option<u32>], next_decode_time_by_stream: &mut [Option<u64>], )`.

Параметры: `file_base_by_stream: &[Option<u64>], track_timescale_by_stream: &[Option<u32>], next_decode_time_by_stream: &mut [Option<u64>],`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 9337: `read_moov_track_timescales`
Контекст: `free`.

Сигнатура: `fn read_moov_track_timescales( file: &mut fs::File, start: u64, end: u64, track_timescale_by_stream: &mut Vec<Option<u32>>, ) -> Result<(), String>`.

Параметры: `file: &mut fs::File, start: u64, end: u64, track_timescale_by_stream: &mut Vec<Option<u32>>,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 9373: `read_trak_track_timescale`
Контекст: `free`.

Сигнатура: `fn read_trak_track_timescale( file: &mut fs::File, start: u64, end: u64, ) -> Result<Option<(u32, u32)>, String>`.

Параметры: `file: &mut fs::File, start: u64, end: u64,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 9404: `read_mdia_timescale`
Контекст: `free`.

Сигнатура: `fn read_mdia_timescale(file: &mut fs::File, start: u64, end: u64) -> Result<Option<u32>, String>`.

Параметры: `file: &mut fs::File, start: u64, end: u64`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 9430: `read_tkhd_track_id`
Контекст: `free`.

Сигнатура: `fn read_tkhd_track_id(file: &mut fs::File, start: u64, end: u64) -> Result<Option<u32>, String>`.

Параметры: `file: &mut fs::File, start: u64, end: u64`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 9450: `read_mdhd_timescale`
Контекст: `free`.

Сигнатура: `fn read_mdhd_timescale(file: &mut fs::File, start: u64, end: u64) -> Result<Option<u32>, String>`.

Параметры: `file: &mut fs::File, start: u64, end: u64`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 9470: `ensure_stream_slot`
Контекст: `free`.

Сигнатура: `fn ensure_stream_slot<T: Clone>(values: &mut Vec<Option<T>>, index: usize)`.

Параметры: `values: &mut Vec<Option<T>>, index: usize`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 9476: `trun_duration_sum`
Контекст: `free`.

Сигнатура: `fn trun_duration_sum( file: &mut fs::File, trun: Mp4TrunInfo, default_sample_duration: Option<u32>, ) -> Result<u64, String>`.

Параметры: `file: &mut fs::File, trun: Mp4TrunInfo, default_sample_duration: Option<u32>,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 9533: `patch_direct_archive_video_timeline_inner`
Контекст: `free`.

Сигнатура: `fn patch_direct_archive_video_timeline_inner( path: &str, max_sample_durations: &[Option<i64>], target_duration_seconds: f64, advise_dontneed: bool, ) -> Result<u32, String>`.

Параметры: `path: &str, max_sample_durations: &[Option<i64>], target_duration_seconds: f64, advise_dontneed: bool,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 9562: `patch_mp4_video_timeline_range`
Контекст: `free`.

Сигнатура: `fn patch_mp4_video_timeline_range( file: &mut fs::File, start: u64, end: u64, max_sample_durations: &[Option<i64>], target_duration_seconds: f64, ) -> Result<u32, String>`.

Параметры: `file: &mut fs::File, start: u64, end: u64, max_sample_durations: &[Option<i64>], target_duration_seconds: f64,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 9606: `patch_moof_video_timeline`
Контекст: `free`.

Сигнатура: `fn patch_moof_video_timeline( file: &mut fs::File, start: u64, end: u64, max_sample_durations: &[Option<i64>], duration_repairs: &[Option<Mp4DurationRepair>], next_tfdt_by_stream: &mut [Option<u64>], ) -> Result<u32, String>`.

Параметры: `file: &mut fs::File, start: u64, end: u64, max_sample_durations: &[Option<i64>], duration_repairs: &[Option<Mp4DurationRepair>], next_tfdt_by_stream: &mut [Option<u64>],`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 9646: `patch_traf_video_timeline`
Контекст: `free`.

Сигнатура: `fn patch_traf_video_timeline( file: &mut fs::File, start: u64, end: u64, traf_index: usize, max_sample_durations: &[Option<i64>], duration_repairs: &[Option<Mp4DurationRepair>], next_tfdt_by_stream: &mut [Option<u64>], ) -> Result<u32, String>`.

Параметры: `file: &mut fs::File, start: u64, end: u64, traf_index: usize, max_sample_durations: &[Option<i64>], duration_repairs: &[Option<Mp4DurationRepair>], next_tfdt_by_stream: &mut [Option<u64>],`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 9761: `read_tfhd_info`
Контекст: `free`.

Сигнатура: `fn read_tfhd_info( file: &mut fs::File, content_offset: u64, end: u64, ) -> Result<Mp4TfhdInfo, String>`.

Параметры: `file: &mut fs::File, content_offset: u64, end: u64,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 9797: `read_tfdt_info`
Контекст: `free`.

Сигнатура: `fn read_tfdt_info( file: &mut fs::File, content_offset: u64, end: u64, ) -> Result<Option<Mp4TfdtInfo>, String>`.

Параметры: `file: &mut fs::File, content_offset: u64, end: u64,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 9822: `mp4_duration_repairs_for_tiny_tracks`
Контекст: `free`.

Сигнатура: `fn mp4_duration_repairs_for_tiny_tracks( file: &mut fs::File, start: u64, end: u64, max_sample_durations: &[Option<i64>], target_duration_seconds: f64, ) -> Result<Vec<Option<Mp4DurationRepair>>, String>`.

Параметры: `file: &mut fs::File, start: u64, end: u64, max_sample_durations: &[Option<i64>], target_duration_seconds: f64,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 9879: `collect_mp4_duration_stats_range`
Контекст: `free`.

Сигнатура: `fn collect_mp4_duration_stats_range( file: &mut fs::File, start: u64, end: u64, max_sample_durations: &[Option<i64>], stats: &mut [Mp4TrackDurationStats], ) -> Result<(), String>`.

Параметры: `file: &mut fs::File, start: u64, end: u64, max_sample_durations: &[Option<i64>], stats: &mut [Mp4TrackDurationStats],`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 9913: `collect_moof_duration_stats`
Контекст: `free`.

Сигнатура: `fn collect_moof_duration_stats( file: &mut fs::File, start: u64, end: u64, max_sample_durations: &[Option<i64>], stats: &mut [Mp4TrackDurationStats], ) -> Result<(), String>`.

Параметры: `file: &mut fs::File, start: u64, end: u64, max_sample_durations: &[Option<i64>], stats: &mut [Mp4TrackDurationStats],`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 9950: `collect_traf_duration_stats`
Контекст: `free`.

Сигнатура: `fn collect_traf_duration_stats( file: &mut fs::File, start: u64, end: u64, traf_index: usize, max_sample_durations: &[Option<i64>], stats: &mut [Mp4TrackDurationStats], ) -> Result<(), String>`.

Параметры: `file: &mut fs::File, start: u64, end: u64, traf_index: usize, max_sample_durations: &[Option<i64>], stats: &mut [Mp4TrackDurationStats],`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 10009: `trun_sample_count`
Контекст: `free`.

Сигнатура: `fn trun_sample_count(file: &mut fs::File, trun: Mp4TrunInfo) -> Result<u32, String>`.

Параметры: `file: &mut fs::File, trun: Mp4TrunInfo`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 10017: `find_sane_trun_duration`
Контекст: `free`.

Сигнатура: `fn find_sane_trun_duration( file: &mut fs::File, trun: Mp4TrunInfo, default_sample_duration: Option<u32>, cap: u32, ) -> Result<Option<u32>, String>`.

Параметры: `file: &mut fs::File, trun: Mp4TrunInfo, default_sample_duration: Option<u32>, cap: u32,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 10029: `patch_trun_sample_durations`
Контекст: `free`.

Сигнатура: `fn patch_trun_sample_durations( file: &mut fs::File, trun: Mp4TrunInfo, default_sample_duration: Option<u32>, replacement_duration: u32, cap: u32, min_duration: u32, ) -> Result<u64, String>`.

Параметры: `file: &mut fs::File, trun: Mp4TrunInfo, default_sample_duration: Option<u32>, replacement_duration: u32, cap: u32, min_duration: u32,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 10049: `scan_trun_durations`
Контекст: `free`.

Сигнатура: `fn scan_trun_durations( file: &mut fs::File, trun: Mp4TrunInfo, cap: u32, patch: Option<(u32, u32, u32)>, ) -> Result<(u64, Option<u32>), String>`.

Параметры: `file: &mut fs::File, trun: Mp4TrunInfo, cap: u32, patch: Option<(u32, u32, u32)>,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 10130: `mp4_sample_duration_cap`
Контекст: `free`.

Сигнатура: `fn mp4_sample_duration_cap(max_duration: i64) -> u32`.

Параметры: `max_duration: i64`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 10134: `patch_direct_archive_mfhd_sequence_with_advice`
Контекст: `free`.

Сигнатура: `fn patch_direct_archive_mfhd_sequence_with_advice( path: &str, sequence_number: u32, ) -> Result<u32, String>`.

Параметры: `path: &str, sequence_number: u32,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 10141: `patch_direct_archive_mfhd_sequence_inner`
Контекст: `free`.

Сигнатура: `fn patch_direct_archive_mfhd_sequence_inner( path: &str, sequence_number: u32, advise_dontneed: bool, ) -> Result<u32, String>`.

Параметры: `path: &str, sequence_number: u32, advise_dontneed: bool,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 10164: `advise_file_dontneed`
Контекст: `free`.

Сигнатура: `fn advise_file_dontneed(file: &fs::File)`.

Параметры: `file: &fs::File`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 10171: `advise_file_dontneed`
Контекст: `free`.

Сигнатура: `fn advise_file_dontneed(_file: &fs::File) {}`.

Параметры: `_file: &fs::File`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 10174: `advise_path_dontneed`
Контекст: `free`.

Сигнатура: `fn advise_path_dontneed(path: &str)`.

Параметры: `path: &str`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 10181: `advise_path_dontneed`
Контекст: `free`.

Сигнатура: `fn advise_path_dontneed(_path: &str) {}`.

Параметры: `_path: &str`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 10183: `patch_mp4_mfhd_sequence_range`
Контекст: `free`.

Сигнатура: `fn patch_mp4_mfhd_sequence_range( file: &mut fs::File, start: u64, end: u64, mut sequence_number: u32, ) -> Result<u32, String>`.

Параметры: `file: &mut fs::File, start: u64, end: u64, mut sequence_number: u32,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 10221: `patch_moof_mfhd_sequence`
Контекст: `free`.

Сигнатура: `fn patch_moof_mfhd_sequence( file: &mut fs::File, start: u64, end: u64, sequence_number: u32, ) -> Result<bool, String>`.

Параметры: `file: &mut fs::File, start: u64, end: u64, sequence_number: u32,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 10259: `patch_mp4_tfdt_range`
Контекст: `free`.

Сигнатура: `fn patch_mp4_tfdt_range( file: &mut fs::File, start: u64, end: u64, stream_start_ticks: &[Option<i64>], ) -> Result<DirectArchiveMp4Info, String>`.

Параметры: `file: &mut fs::File, start: u64, end: u64, stream_start_ticks: &[Option<i64>],`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 10305: `patch_moof_tfdt`
Контекст: `free`.

Сигнатура: `fn patch_moof_tfdt( file: &mut fs::File, start: u64, end: u64, stream_start_ticks: &[Option<i64>], ) -> Result<Option<u64>, String>`.

Параметры: `file: &mut fs::File, start: u64, end: u64, stream_start_ticks: &[Option<i64>],`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 10346: `patch_traf_tfdt`
Контекст: `free`.

Сигнатура: `fn patch_traf_tfdt( file: &mut fs::File, start: u64, end: u64, traf_index: usize, stream_start_ticks: &[Option<i64>], ) -> Result<Option<u64>, String>`.

Параметры: `file: &mut fs::File, start: u64, end: u64, traf_index: usize, stream_start_ticks: &[Option<i64>],`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 10410: `read_tfdt_base_decode_time`
Контекст: `free`.

Сигнатура: `fn read_tfdt_base_decode_time( file: &mut fs::File, offset: u64, version: u8, ) -> Result<u64, String>`.

Параметры: `file: &mut fs::File, offset: u64, version: u8,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 10426: `write_tfdt_base_decode_time`
Контекст: `free`.

Сигнатура: `fn write_tfdt_base_decode_time( file: &mut fs::File, offset: u64, version: u8, ticks: u64, ) -> Result<(), String>`.

Параметры: `file: &mut fs::File, offset: u64, version: u8, ticks: u64,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 10446: `read_mp4_box_header`
Контекст: `free`.

Сигнатура: `fn read_mp4_box_header( file: &mut fs::File, offset: u64, limit: u64, ) -> Result<Option<Mp4BoxHeader>, String>`.

Параметры: `file: &mut fs::File, offset: u64, limit: u64,`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 10485: `read_exact_at`
Контекст: `free`.

Сигнатура: `fn read_exact_at(file: &mut fs::File, offset: u64, buffer: &mut [u8]) -> Result<(), String>`.

Параметры: `file: &mut fs::File, offset: u64, buffer: &mut [u8]`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 10492: `read_u32_at`
Контекст: `free`.

Сигнатура: `fn read_u32_at(file: &mut fs::File, offset: u64) -> Result<u32, String>`.

Параметры: `file: &mut fs::File, offset: u64`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 10498: `write_u32_at`
Контекст: `free`.

Сигнатура: `fn write_u32_at(file: &mut fs::File, offset: u64, value: u32) -> Result<(), String>`.

Параметры: `file: &mut fs::File, offset: u64, value: u32`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 10505: `sha256_hex_range`
Контекст: `free`.

Сигнатура: `fn sha256_hex_range(file: &mut fs::File, offset: u64, length: u64) -> Result<String, String>`.

Параметры: `file: &mut fs::File, offset: u64, length: u64`.

Назначение: MP4 patch/parser helper: читает или патчит fMP4 boxes/durations/timeline fields после muxing segment file.

### line 10512: `sha256_hex`
Контекст: `free`.

Сигнатура: `fn sha256_hex(bytes: &[u8]) -> String`.

Параметры: `bytes: &[u8]`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 10523: `process_ingest_packet`
Контекст: `free`.

Сигнатура: `fn process_ingest_packet( config: &IngestConfig, shared: &SharedState, input_stream_infos: &[InputStreamInfo], ist_index: usize, mut packet: ffmpeg::Packet, ist_time_bases: &[Rational], generated_durations: &[i64], generated_next_dts: &mut [Option<i64>], timestamp_states: &mut [TimestampState], stream_mapping: &[i32], bitstream_filters: &mut [Option<BitstreamFilter>], pending_packets: &mut [Option<ffmpeg::Packet>], octx: &mut format::context::Output, ) -> Result<(), String>`.

Параметры: `config: &IngestConfig, shared: &SharedState, input_stream_infos: &[InputStreamInfo], ist_index: usize, mut packet: ffmpeg::Packet, ist_time_bases: &[Rational], generated_durations: &[i64], generated_next_dts: &mut [Option<i64>], timestamp_states: &mut [TimestampState], stream_mapping: &[i32], bitstream_filters: &mut [Option<BitstreamFilter>], pending_packets: &mut [Option<ffmpeg::Packet>], octx: &mut format::context::Output,`.

Назначение: Ingest loop helper: читает input packets, маппит streams, обновляет counters и передаёт данные в archive/live pipeline.

### line 10615: `write_mapped_ingest_packet`
Контекст: `free`.

Сигнатура: `fn write_mapped_ingest_packet( timestamp_plan: &license_guard::IngestTimestampPlan, shared: &SharedState, ist_index: usize, mapped: usize, mut packet: ffmpeg::Packet, ist_time_bases: &[Rational], generated_durations: &[i64], timestamp_states: &mut [TimestampState], pending_packets: &mut [Option<ffmpeg::Packet>], octx: &mut format::context::Output, ) -> Result<(), String>`.

Параметры: `timestamp_plan: &license_guard::IngestTimestampPlan, shared: &SharedState, ist_index: usize, mapped: usize, mut packet: ffmpeg::Packet, ist_time_bases: &[Rational], generated_durations: &[i64], timestamp_states: &mut [TimestampState], pending_packets: &mut [Option<ffmpeg::Packet>], octx: &mut format::context::Output,`.

Назначение: Ingest loop helper: читает input packets, маппит streams, обновляет counters и передаёт данные в archive/live pipeline.

### line 10668: `count_packet_stats`
Контекст: `free`.

Сигнатура: `fn count_packet_stats(shared: &SharedState, medium: media::Type, bytes_in: usize)`.

Параметры: `shared: &SharedState, medium: media::Type, bytes_in: usize`.

Назначение: Ingest loop helper: читает input packets, маппит streams, обновляет counters и передаёт данные в archive/live pipeline.

### line 10672: `count_ingest_packet_stats`
Контекст: `free`.

Сигнатура: `fn count_ingest_packet_stats(stats: &IngestStats, medium: media::Type, bytes_in: usize)`.

Параметры: `stats: &IngestStats, medium: media::Type, bytes_in: usize`.

Назначение: Ingest loop helper: читает input packets, маппит streams, обновляет counters и передаёт данные в archive/live pipeline.

### line 10691: `packet_size_bucket_index`
Контекст: `free`.

Сигнатура: `fn packet_size_bucket_index(bytes_in: usize) -> usize`.

Параметры: `bytes_in: usize`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 10698: `fill_missing_input_timestamps`
Контекст: `free`.

Сигнатура: `fn fill_missing_input_timestamps( packet: &mut ffmpeg::Packet, next_dts: &mut Option<i64>, estimated_duration: i64, )`.

Параметры: `packet: &mut ffmpeg::Packet, next_dts: &mut Option<i64>, estimated_duration: i64,`.

Назначение: Ingest loop helper: читает input packets, маппит streams, обновляет counters и передаёт данные в archive/live pipeline.

### line 10726: `estimated_frame_duration`
Контекст: `free`.

Сигнатура: `fn estimated_frame_duration(time_base: Rational, avg_frame_rate: Rational, rate: Rational) -> i64`.

Параметры: `time_base: Rational, avg_frame_rate: Rational, rate: Rational`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 10752: `ingest_generated_duration`
Контекст: `free`.

Сигнатура: `fn ingest_generated_duration( medium: media::Type, codec_id: codec::Id, time_base: Rational, avg_frame_rate: Rational, rate: Rational, ) -> i64`.

Параметры: `medium: media::Type, codec_id: codec::Id, time_base: Rational, avg_frame_rate: Rational, rate: Rational,`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 10766: `normalize_packet_duration`
Контекст: `free`.

Сигнатура: `fn normalize_packet_duration( packet: &mut ffmpeg::Packet, input_time_base: Rational, output_time_base: Rational, estimated_input_duration: i64, )`.

Параметры: `packet: &mut ffmpeg::Packet, input_time_base: Rational, output_time_base: Rational, estimated_input_duration: i64,`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 10781: `normalize_packet_duration_with_max_multiplier`
Контекст: `free`.

Сигнатура: `fn normalize_packet_duration_with_max_multiplier( packet: &mut ffmpeg::Packet, input_time_base: Rational, output_time_base: Rational, estimated_input_duration: i64, max_multiplier: i64, )`.

Параметры: `packet: &mut ffmpeg::Packet, input_time_base: Rational, output_time_base: Rational, estimated_input_duration: i64, max_multiplier: i64,`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 10798: `normalize_packet_duration_with_limits`
Контекст: `free`.

Сигнатура: `fn normalize_packet_duration_with_limits( packet: &mut ffmpeg::Packet, input_time_base: Rational, output_time_base: Rational, estimated_input_duration: i64, max_multiplier: i64, max_duration: Option<i64>, )`.

Параметры: `packet: &mut ffmpeg::Packet, input_time_base: Rational, output_time_base: Rational, estimated_input_duration: i64, max_multiplier: i64, max_duration: Option<i64>,`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 10824: `cap_duration`
Контекст: `free`.

Сигнатура: `fn cap_duration(duration: i64, max_duration: Option<i64>) -> i64`.

Параметры: `duration: i64, max_duration: Option<i64>`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 10833: `direct_archive_stream_max_sample_duration_ticks`
Контекст: `free`.

Сигнатура: `fn direct_archive_stream_max_sample_duration_ticks( medium: media::Type, codec_id: codec::Id, time_base: Rational, ) -> Option<i64>`.

Параметры: `medium: media::Type, codec_id: codec::Id, time_base: Rational,`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 10853: `aac_frame_duration_ticks`
Контекст: `free`.

Сигнатура: `fn aac_frame_duration_ticks(_time_base: Rational) -> i64`.

Параметры: `_time_base: Rational`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 10860: `duration_seconds_to_ticks`
Контекст: `free`.

Сигнатура: `fn duration_seconds_to_ticks(seconds: i64, time_base: Rational) -> i64`.

Параметры: `seconds: i64, time_base: Rational`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 10876: `sane_packet_duration_with_limits`
Контекст: `free`.

Сигнатура: `fn sane_packet_duration_with_limits( duration: i64, estimated_duration: i64, max_multiplier: i64, max_duration: Option<i64>, ) -> i64`.

Параметры: `duration: i64, estimated_duration: i64, max_multiplier: i64, max_duration: Option<i64>,`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 10892: `sane_duration`
Контекст: `free`.

Сигнатура: `fn sane_duration(duration: i64, estimated_duration: i64) -> i64`.

Параметры: `duration: i64, estimated_duration: i64`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 10896: `sane_duration_with_max_multiplier`
Контекст: `free`.

Сигнатура: `fn sane_duration_with_max_multiplier( duration: i64, estimated_duration: i64, max_multiplier: i64, ) -> i64`.

Параметры: `duration: i64, estimated_duration: i64, max_multiplier: i64,`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 10913: `export_mp4`
Контекст: `free`.

Сигнатура: `fn export_mp4( input_url: &str, output_path: &str, timestamp_plan: &license_guard::IngestTimestampPlan, max_duration_seconds: Option<f64>, video_only: bool, fragmented: bool, force_single_video_frame_duration_seconds: Option<f64>, ) -> Result<(), String>`.

Параметры: `input_url: &str, output_path: &str, timestamp_plan: &license_guard::IngestTimestampPlan, max_duration_seconds: Option<f64>, video_only: bool, fragmented: bool, force_single_video_frame_duration_seconds: Option<f64>,`.

Назначение: Export/transcode helper: собирает MP4/fMP4/timelapse output из archive inputs или concat list.

### line 11070: `export_fmp4_concat`
Контекст: `free`.

Сигнатура: `fn export_fmp4_concat( input_paths: &[String], output_path: &str, frame_duration_seconds: f64, ) -> Result<(), String>`.

Параметры: `input_paths: &[String], output_path: &str, frame_duration_seconds: f64,`.

Назначение: Export/transcode helper: собирает MP4/fMP4/timelapse output из archive inputs или concat list.

### line 11186: `export_fmp4_timelapse_transcode`
Контекст: `free`.

Сигнатура: `fn export_fmp4_timelapse_transcode( input_paths: &[String], output_path: &str, frame_duration_seconds: f64, max_width: u32, bit_rate: usize, crf: u8, ) -> Result<(), String>`.

Параметры: `input_paths: &[String], output_path: &str, frame_duration_seconds: f64, max_width: u32, bit_rate: usize, crf: u8,`.

Назначение: Export/transcode helper: собирает MP4/fMP4/timelapse output из archive inputs или concat list.

### line 11344: `encode_timelapse_frame`
Контекст: `free`.

Сигнатура: `fn encode_timelapse_frame( encoder: &mut ffmpeg::codec::encoder::video::Encoder, octx: &mut format::context::Output, output_stream_index: usize, output_time_base: Rational, frame: &frame::Video, pts: i64, frame_duration_ticks: i64, ) -> Result<(), String>`.

Параметры: `encoder: &mut ffmpeg::codec::encoder::video::Encoder, octx: &mut format::context::Output, output_stream_index: usize, output_time_base: Rational, frame: &frame::Video, pts: i64, frame_duration_ticks: i64,`.

Назначение: Timelapse helper: декодирует frame source, нормализует geometry/frame-rate и кодирует timelapse segment/export output.

### line 11370: `drain_timelapse_encoder_packets`
Контекст: `free`.

Сигнатура: `fn drain_timelapse_encoder_packets( encoder: &mut ffmpeg::codec::encoder::video::Encoder, octx: &mut format::context::Output, output_stream_index: usize, output_time_base: Rational, frame_duration_ticks: i64, ) -> Result<usize, String>`.

Параметры: `encoder: &mut ffmpeg::codec::encoder::video::Encoder, octx: &mut format::context::Output, output_stream_index: usize, output_time_base: Rational, frame_duration_ticks: i64,`.

Назначение: Timelapse helper: декодирует frame source, нормализует geometry/frame-rate и кодирует timelapse segment/export output.

### line 11410: `timelapse_frame_rate`
Контекст: `free`.

Сигнатура: `fn timelapse_frame_rate(frame_duration_seconds: f64) -> Rational`.

Параметры: `frame_duration_seconds: f64`.

Назначение: Timelapse helper: декодирует frame source, нормализует geometry/frame-rate и кодирует timelapse segment/export output.

### line 11420: `decode_first_timelapse_frame`
Контекст: `free`.

Сигнатура: `fn decode_first_timelapse_frame(input_path: &str) -> Result<frame::Video, String>`.

Параметры: `input_path: &str`.

Назначение: Timelapse helper: декодирует frame source, нормализует geometry/frame-rate и кодирует timelapse segment/export output.

### line 11459: `receive_timelapse_frame`
Контекст: `free`.

Сигнатура: `fn receive_timelapse_frame( decoder: &mut ffmpeg::decoder::Video, ) -> Result<Option<frame::Video>, String>`.

Параметры: `decoder: &mut ffmpeg::decoder::Video,`.

Назначение: Timelapse helper: декодирует frame source, нормализует geometry/frame-rate и кодирует timelapse segment/export output.

### line 11476: `convert_timelapse_frame`
Контекст: `free`.

Сигнатура: `fn convert_timelapse_frame( decoded: &frame::Video, target_width: u32, target_height: u32, ) -> Result<frame::Video, String>`.

Параметры: `decoded: &frame::Video, target_width: u32, target_height: u32,`.

Назначение: Timelapse helper: декодирует frame source, нормализует geometry/frame-rate и кодирует timelapse segment/export output.

### line 11511: `timelapse_output_dimensions`
Контекст: `free`.

Сигнатура: `fn timelapse_output_dimensions( input_width: u32, input_height: u32, max_width: u32, ) -> Result<(u32, u32), String>`.

Параметры: `input_width: u32, input_height: u32, max_width: u32,`.

Назначение: Timelapse helper: декодирует frame source, нормализует geometry/frame-rate и кодирует timelapse segment/export output.

### line 11545: `open_concat_input`
Контекст: `free`.

Сигнатура: `fn open_concat_input(input_path: &str) -> Result<format::context::Input, String>`.

Параметры: `input_path: &str`.

Назначение: Export/transcode helper: собирает MP4/fMP4/timelapse output из archive inputs или concat list.

### line 11553: `write_first_video_packet_for_concat`
Контекст: `free`.

Сигнатура: `fn write_first_video_packet_for_concat( ictx: &mut format::context::Input, input_path: &str, input_stream_index: usize, input_time_base: Rational, expected_codec_id: codec::Id, octx: &mut format::context::Output, output_stream_index: usize, output_time_base: Rational, frame_duration_ticks: i64, next_dts: &mut i64, ) -> Result<bool, String>`.

Параметры: `ictx: &mut format::context::Input, input_path: &str, input_stream_index: usize, input_time_base: Rational, expected_codec_id: codec::Id, octx: &mut format::context::Output, output_stream_index: usize, output_time_base: Rational, frame_duration_ticks: i64, next_dts: &mut i64,`.

Назначение: Export/transcode helper: собирает MP4/fMP4/timelapse output из archive inputs или concat list.

### line 11588: `duration_limit_ticks`
Контекст: `free`.

Сигнатура: `fn duration_limit_ticks(seconds: f64, time_base: Rational) -> Option<i64>`.

Параметры: `seconds: f64, time_base: Rational`.

Назначение: Export/transcode helper: собирает MP4/fMP4/timelapse output из archive inputs или concat list.

### line 11609: `export_jpeg`
Контекст: `free`.

Сигнатура: `fn export_jpeg(input_url: &str, output_path: &str, target_width: u32) -> Result<(), String>`.

Параметры: `input_url: &str, output_path: &str, target_width: u32`.

Назначение: Export/transcode helper: собирает MP4/fMP4/timelapse output из archive inputs или concat list.

### line 11649: `jpeg_preview_dimensions`
Контекст: `free`.

Сигнатура: `fn jpeg_preview_dimensions( input_width: u32, input_height: u32, target_width: u32, ) -> Result<(u32, u32), String>`.

Параметры: `input_width: u32, input_height: u32, target_width: u32,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 11675: `receive_jpeg_frame`
Контекст: `free`.

Сигнатура: `fn receive_jpeg_frame( decoder: &mut ffmpeg::decoder::Video, target_width: u32, ) -> Result<Option<frame::Video>, String>`.

Параметры: `decoder: &mut ffmpeg::decoder::Video, target_width: u32,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 11693: `convert_jpeg_frame`
Контекст: `free`.

Сигнатура: `fn convert_jpeg_frame(decoded: &frame::Video, target_width: u32) -> Result<frame::Video, String>`.

Параметры: `decoded: &frame::Video, target_width: u32`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 11728: `encode_jpeg_frame`
Контекст: `free`.

Сигнатура: `fn encode_jpeg_frame(frame: &frame::Video, output_path: &str) -> Result<(), String>`.

Параметры: `frame: &frame::Video, output_path: &str`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 11793: `normalize_packet_timestamps`
Контекст: `free`.

Сигнатура: `fn normalize_packet_timestamps( packet: &mut ffmpeg::Packet, state: &mut TimestampState, plan: &license_guard::IngestTimestampPlan, clamp_large_gaps: bool, )`.

Параметры: `packet: &mut ffmpeg::Packet, state: &mut TimestampState, plan: &license_guard::IngestTimestampPlan, clamp_large_gaps: bool,`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 11875: `force_monotonic_direct_archive_timestamps`
Контекст: `free`.

Сигнатура: `fn force_monotonic_direct_archive_timestamps( packet: &mut ffmpeg::Packet, state: &mut TimestampState, previous_dts: Option<i64>, max_duration: Option<i64>, ) -> bool`.

Параметры: `packet: &mut ffmpeg::Packet, state: &mut TimestampState, previous_dts: Option<i64>, max_duration: Option<i64>,`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 11941: `direct_archive_forward_gap_too_large`
Контекст: `free`.

Сигнатура: `fn direct_archive_forward_gap_too_large(dts: i64, previous_dts: i64, duration_step: i64) -> bool`.

Параметры: `dts: i64, previous_dts: i64, duration_step: i64`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 11947: `timestamp_monotonic_step`
Контекст: `free`.

Сигнатура: `fn timestamp_monotonic_step(duration_step: i64) -> i64`.

Параметры: `duration_step: i64`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 11951: `timestamp_duration_step`
Контекст: `free`.

Сигнатура: `fn timestamp_duration_step(packet: &ffmpeg::Packet, state: &TimestampState) -> i64`.

Параметры: `packet: &ffmpeg::Packet, state: &TimestampState`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 11960: `write_packet_with_next_duration`
Контекст: `free`.

Сигнатура: `fn write_packet_with_next_duration( packet: ffmpeg::Packet, pending_packet: &mut Option<ffmpeg::Packet>, octx: &mut format::context::Output, interleaved: bool, ) -> Result<(), String>`.

Параметры: `packet: ffmpeg::Packet, pending_packet: &mut Option<ffmpeg::Packet>, octx: &mut format::context::Output, interleaved: bool,`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 11975: `write_packet_with_next_duration_with_max_multiplier`
Контекст: `free`.

Сигнатура: `fn write_packet_with_next_duration_with_max_multiplier( packet: ffmpeg::Packet, pending_packet: &mut Option<ffmpeg::Packet>, octx: &mut format::context::Output, interleaved: bool, max_duration_multiplier: i64, ) -> Result<(), String>`.

Параметры: `packet: ffmpeg::Packet, pending_packet: &mut Option<ffmpeg::Packet>, octx: &mut format::context::Output, interleaved: bool, max_duration_multiplier: i64,`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 11992: `write_packet_with_next_duration_with_limits`
Контекст: `free`.

Сигнатура: `fn write_packet_with_next_duration_with_limits( packet: ffmpeg::Packet, pending_packet: &mut Option<ffmpeg::Packet>, octx: &mut format::context::Output, interleaved: bool, max_duration_multiplier: i64, max_duration: Option<i64>, ) -> Result<(), String>`.

Параметры: `packet: ffmpeg::Packet, pending_packet: &mut Option<ffmpeg::Packet>, octx: &mut format::context::Output, interleaved: bool, max_duration_multiplier: i64, max_duration: Option<i64>,`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 12017: `write_direct_archive_packet_with_reorder`
Контекст: `free`.

Сигнатура: `fn write_direct_archive_packet_with_reorder( packet: ffmpeg::Packet, mapped: usize, output_time_bases: &[Rational], stream_priorities: &[u8], pending_packets: &mut [Option<ffmpeg::Packet>], ready_packets: &mut BinaryHeap<Reverse<ReadyMuxPacket>>, ready_serial: &mut u64, ready_streams_seen: &mut [bool], mux_mode: &mut DirectArchiveMuxMode, octx: &mut format::context::Output, stats: &IngestStats, max_duration_multiplier: i64, max_duration: Option<i64>, ) -> Result<(), String>`.

Параметры: `packet: ffmpeg::Packet, mapped: usize, output_time_bases: &[Rational], stream_priorities: &[u8], pending_packets: &mut [Option<ffmpeg::Packet>], ready_packets: &mut BinaryHeap<Reverse<ReadyMuxPacket>>, ready_serial: &mut u64, ready_streams_seen: &mut [bool], mux_mode: &mut DirectArchiveMuxMode, octx: &mut format::context::Output, stats: &IngestStats, max_duration_multiplier: i64, max_duration: Option<i64>,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 12078: `direct_archive_mux_bucket`
Контекст: `free`.

Сигнатура: `fn direct_archive_mux_bucket( pending_packet_count: usize, mapped: usize, mux_mode_before: DirectArchiveMuxMode, mux_mode_after: DirectArchiveMuxMode, ) -> DirectArchiveMuxBucket`.

Параметры: `pending_packet_count: usize, mapped: usize, mux_mode_before: DirectArchiveMuxMode, mux_mode_after: DirectArchiveMuxMode,`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 12102: `add_direct_archive_mux_bucket_ns`
Контекст: `free`.

Сигнатура: `fn add_direct_archive_mux_bucket_ns(stats: &IngestStats, bucket: DirectArchiveMuxBucket, ns: u64)`.

Параметры: `stats: &IngestStats, bucket: DirectArchiveMuxBucket, ns: u64`.

Назначение: Metrics helper: обновляет atomic counters/maxima или собирает timing/stage accounting для Dashboard/API.

### line 12111: `add_direct_archive_mux_bucket_cpu_ns`
Контекст: `free`.

Сигнатура: `fn add_direct_archive_mux_bucket_cpu_ns( stats: &IngestStats, bucket: DirectArchiveMuxBucket, ns: u64, )`.

Параметры: `stats: &IngestStats, bucket: DirectArchiveMuxBucket, ns: u64,`.

Назначение: Metrics helper: обновляет atomic counters/maxima или собирает timing/stage accounting для Dashboard/API.

### line 12126: `add_direct_output_write_bucket_ns`
Контекст: `free`.

Сигнатура: `fn add_direct_output_write_bucket_ns( stats: &IngestStats, bucket: Option<DirectArchiveMuxBucket>, ns: u64, )`.

Параметры: `stats: &IngestStats, bucket: Option<DirectArchiveMuxBucket>, ns: u64,`.

Назначение: Metrics helper: обновляет atomic counters/maxima или собирает timing/stage accounting для Dashboard/API.

### line 12142: `add_direct_output_write_bucket_cpu_ns`
Контекст: `free`.

Сигнатура: `fn add_direct_output_write_bucket_cpu_ns( stats: &IngestStats, bucket: Option<DirectArchiveMuxBucket>, ns: u64, )`.

Параметры: `stats: &IngestStats, bucket: Option<DirectArchiveMuxBucket>, ns: u64,`.

Назначение: Metrics helper: обновляет atomic counters/maxima или собирает timing/stage accounting для Dashboard/API.

### line 12165: `write_direct_archive_reorder_fallback_packet`
Контекст: `free`.

Сигнатура: `fn write_direct_archive_reorder_fallback_packet( packet: ffmpeg::Packet, mapped: usize, output_time_bases: &[Rational], stream_priorities: &[u8], pending_packets: &mut [Option<ffmpeg::Packet>], ready_packets: &mut BinaryHeap<Reverse<ReadyMuxPacket>>, ready_serial: &mut u64, ready_streams_seen: &mut [bool], octx: &mut format::context::Output, stats: &IngestStats, max_duration_multiplier: i64, max_duration: Option<i64>, ) -> Result<(), String>`.

Параметры: `packet: ffmpeg::Packet, mapped: usize, output_time_bases: &[Rational], stream_priorities: &[u8], pending_packets: &mut [Option<ffmpeg::Packet>], ready_packets: &mut BinaryHeap<Reverse<ReadyMuxPacket>>, ready_serial: &mut u64, ready_streams_seen: &mut [bool], octx: &mut format::context::Output, stats: &IngestStats, max_duration_multiplier: i64, max_duration: Option<i64>,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 12214: `write_direct_archive_fast_multi_stream_packet`
Контекст: `free`.

Сигнатура: `fn write_direct_archive_fast_multi_stream_packet( packet: ffmpeg::Packet, mapped: usize, output_time_bases: &[Rational], stream_priorities: &[u8], pending_packets: &mut [Option<ffmpeg::Packet>], ready_packets: &mut BinaryHeap<Reverse<ReadyMuxPacket>>, ready_serial: &mut u64, ready_streams_seen: &mut [bool], mux_mode: &mut DirectArchiveMuxMode, octx: &mut format::context::Output, stats: &IngestStats, max_duration_multiplier: i64, max_duration: Option<i64>, ) -> Result<(), String>`.

Параметры: `packet: ffmpeg::Packet, mapped: usize, output_time_bases: &[Rational], stream_priorities: &[u8], pending_packets: &mut [Option<ffmpeg::Packet>], ready_packets: &mut BinaryHeap<Reverse<ReadyMuxPacket>>, ready_serial: &mut u64, ready_streams_seen: &mut [bool], mux_mode: &mut DirectArchiveMuxMode, octx: &mut format::context::Output, stats: &IngestStats, max_duration_multiplier: i64, max_duration: Option<i64>,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 12319: `write_direct_archive_single_stream_packet`
Контекст: `free`.

Сигнатура: `fn write_direct_archive_single_stream_packet( packet: ffmpeg::Packet, pending_packets: &mut [Option<ffmpeg::Packet>], ready_streams_seen: &mut [bool], octx: &mut format::context::Output, stats: &IngestStats, max_duration_multiplier: i64, max_duration: Option<i64>, ) -> Result<(), String>`.

Параметры: `packet: ffmpeg::Packet, pending_packets: &mut [Option<ffmpeg::Packet>], ready_streams_seen: &mut [bool], octx: &mut format::context::Output, stats: &IngestStats, max_duration_multiplier: i64, max_duration: Option<i64>,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 12358: `push_direct_archive_ready_packet`
Контекст: `free`.

Сигнатура: `fn push_direct_archive_ready_packet( mapped: usize, packet: ffmpeg::Packet, output_time_bases: &[Rational], stream_priorities: &[u8], ready_packets: &mut BinaryHeap<Reverse<ReadyMuxPacket>>, ready_serial: &mut u64, ready_streams_seen: &mut [bool], )`.

Параметры: `mapped: usize, packet: ffmpeg::Packet, output_time_bases: &[Rational], stream_priorities: &[u8], ready_packets: &mut BinaryHeap<Reverse<ReadyMuxPacket>>, ready_serial: &mut u64, ready_streams_seen: &mut [bool],`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 12386: `drain_direct_archive_ready_packets`
Контекст: `free`.

Сигнатура: `fn drain_direct_archive_ready_packets( pending_packets: &[Option<ffmpeg::Packet>], output_time_bases: &[Rational], ready_streams_seen: &[bool], ready_packets: &mut BinaryHeap<Reverse<ReadyMuxPacket>>, octx: &mut format::context::Output, stats: &IngestStats, mux_bucket: DirectArchiveMuxBucket, force: bool, ) -> Result<(), String>`.

Параметры: `pending_packets: &[Option<ffmpeg::Packet>], output_time_bases: &[Rational], ready_streams_seen: &[bool], ready_packets: &mut BinaryHeap<Reverse<ReadyMuxPacket>>, octx: &mut format::context::Output, stats: &IngestStats, mux_bucket: DirectArchiveMuxBucket, force: bool,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 12454: `direct_archive_reorder_ready_to_start`
Контекст: `free`.

Сигнатура: `fn direct_archive_reorder_ready_to_start(ready_streams_seen: &[bool]) -> bool`.

Параметры: `ready_streams_seen: &[bool]`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 12458: `direct_archive_reorder_stream_priority`
Контекст: `free`.

Сигнатура: `fn direct_archive_reorder_stream_priority(medium: media::Type) -> u8`.

Параметры: `medium: media::Type`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 12469: `direct_archive_reorder_watermark`
Контекст: `free`.

Сигнатура: `fn direct_archive_reorder_watermark( pending_packets: &[Option<ffmpeg::Packet>], output_time_bases: &[Rational], ) -> Option<i64>`.

Параметры: `pending_packets: &[Option<ffmpeg::Packet>], output_time_bases: &[Rational],`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 12488: `direct_archive_fast_interleave_fallback_gap_us`
Контекст: `free`.

Сигнатура: `fn direct_archive_fast_interleave_fallback_gap_us( mapped: usize, packet: &ffmpeg::Packet, output_time_bases: &[Rational], pending_packets: &[Option<ffmpeg::Packet>], ) -> Option<u64>`.

Параметры: `mapped: usize, packet: &ffmpeg::Packet, output_time_bases: &[Rational], pending_packets: &[Option<ffmpeg::Packet>],`.

Назначение: Direct archive helper: отвечает за segment lifecycle, mux mode, rotation, commit, timestamps или runtime tuning direct fMP4 записи.

### line 12525: `flush_direct_archive_fast_packets`
Контекст: `free`.

Сигнатура: `fn flush_direct_archive_fast_packets( pending_packets: &mut [Option<ffmpeg::Packet>], ready_packets: &mut BinaryHeap<Reverse<ReadyMuxPacket>>, ready_serial: &mut u64, ready_streams_seen: &mut [bool], stream_priorities: &[u8], output_time_bases: &[Rational], octx: &mut format::context::Output, stats: &IngestStats, mux_bucket: DirectArchiveMuxBucket, ) -> Result<(), String>`.

Параметры: `pending_packets: &mut [Option<ffmpeg::Packet>], ready_packets: &mut BinaryHeap<Reverse<ReadyMuxPacket>>, ready_serial: &mut u64, ready_streams_seen: &mut [bool], stream_priorities: &[u8], output_time_bases: &[Rational], octx: &mut format::context::Output, stats: &IngestStats, mux_bucket: DirectArchiveMuxBucket,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 12583: `flush_direct_archive_reorder`
Контекст: `free`.

Сигнатура: `fn flush_direct_archive_reorder( pending_packets: &mut [Option<ffmpeg::Packet>], ready_packets: &mut BinaryHeap<Reverse<ReadyMuxPacket>>, ready_serial: &mut u64, ready_streams_seen: &mut [bool], stream_priorities: &[u8], output_time_bases: &[Rational], octx: &mut format::context::Output, stats: &IngestStats, ) -> Result<(), String>`.

Параметры: `pending_packets: &mut [Option<ffmpeg::Packet>], ready_packets: &mut BinaryHeap<Reverse<ReadyMuxPacket>>, ready_serial: &mut u64, ready_streams_seen: &mut [bool], stream_priorities: &[u8], output_time_bases: &[Rational], octx: &mut format::context::Output, stats: &IngestStats,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 12619: `packet_sort_dts`
Контекст: `free`.

Сигнатура: `fn packet_sort_dts(packet: &ffmpeg::Packet) -> i64`.

Параметры: `packet: &ffmpeg::Packet`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 12623: `packet_sort_dts_us`
Контекст: `free`.

Сигнатура: `fn packet_sort_dts_us(packet: &ffmpeg::Packet, time_base: Rational) -> i64`.

Параметры: `packet: &ffmpeg::Packet, time_base: Rational`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 12631: `sanitize_direct_archive_packet_for_movenc`
Контекст: `free`.

Сигнатура: `fn sanitize_direct_archive_packet_for_movenc(packet: &mut ffmpeg::Packet)`.

Параметры: `packet: &mut ffmpeg::Packet`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 12655: `flush_pending_packets`
Контекст: `free`.

Сигнатура: `fn flush_pending_packets( pending_packets: &mut [Option<ffmpeg::Packet>], octx: &mut format::context::Output, ) -> Result<(), String>`.

Параметры: `pending_packets: &mut [Option<ffmpeg::Packet>], octx: &mut format::context::Output,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 12670: `write_packet_to_output`
Контекст: `free`.

Сигнатура: `fn write_packet_to_output( packet: &mut ffmpeg::Packet, octx: &mut format::context::Output, interleaved: bool, ) -> Result<(), String>`.

Параметры: `packet: &mut ffmpeg::Packet, octx: &mut format::context::Output, interleaved: bool,`.

Назначение: Direct archive output helper: обслуживает custom AVIO/file writer, flush/seek/write callbacks и запись пакетов в FFmpeg output context.

### line 12689: `write_direct_packet_to_output`
Контекст: `free`.

Сигнатура: `fn write_direct_packet_to_output( packet: &mut ffmpeg::Packet, octx: &mut format::context::Output, stats: &IngestStats, interleaved: bool, mux_bucket: Option<DirectArchiveMuxBucket>, ) -> Result<(), String>`.

Параметры: `packet: &mut ffmpeg::Packet, octx: &mut format::context::Output, stats: &IngestStats, interleaved: bool, mux_bucket: Option<DirectArchiveMuxBucket>,`.

Назначение: Direct archive output helper: обслуживает custom AVIO/file writer, flush/seek/write callbacks и запись пакетов в FFmpeg output context.

### line 12737: `finish_output`
Контекст: `free`.

Сигнатура: `fn finish_output( pending_packets: &mut [Option<ffmpeg::Packet>], octx: &mut format::context::Output, ) -> Result<(), String>`.

Параметры: `pending_packets: &mut [Option<ffmpeg::Packet>], octx: &mut format::context::Output,`.

Назначение: Direct archive output helper: обслуживает custom AVIO/file writer, flush/seek/write callbacks и запись пакетов в FFmpeg output context.

### line 12749: `maybe_broadcast_webrtc_sample`
Контекст: `free`.

Сигнатура: `fn maybe_broadcast_webrtc_sample( config: &IngestConfig, stats: &IngestStats, stream_info: &InputStreamInfo, packet: &ffmpeg::Packet, input_time_base: Rational, estimated_duration: i64, )`.

Параметры: `config: &IngestConfig, stats: &IngestStats, stream_info: &InputStreamInfo, packet: &ffmpeg::Packet, input_time_base: Rational, estimated_duration: i64,`.

Назначение: WebRTC bridge helper: создаёт/обновляет WHEP sessions или передаёт encoded media samples в native WebRTC runtime.

### line 12906: `hls_audio_codec_compatible`
Контекст: `free`.

Сигнатура: `fn hls_audio_codec_compatible(codec_id: codec::Id) -> bool`.

Параметры: `codec_id: codec::Id`.

Назначение: HLS/input helper: определяет HLS/audio compatibility или обслуживает переоткрытие HLS source для direct archive.

### line 12913: `copy_audio_stream`
Контекст: `free`.

Сигнатура: `fn copy_audio_stream(config: &IngestConfig, codec_id: codec::Id) -> bool`.

Параметры: `config: &IngestConfig, codec_id: codec::Id`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 12919: `transcode_audio_to_aac`
Контекст: `free`.

Сигнатура: `fn transcode_audio_to_aac(config: &IngestConfig) -> bool`.

Параметры: `config: &IngestConfig`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 12923: `aac_audio_specific_config_from_adts`
Контекст: `free`.

Сигнатура: `fn aac_audio_specific_config_from_adts(data: &[u8]) -> Option<[u8; 2]>`.

Параметры: `data: &[u8]`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 12952: `aac_audio_specific_config_from_parameters`
Контекст: `free`.

Сигнатура: `fn aac_audio_specific_config_from_parameters(parameters: &codec::Parameters) -> Option<[u8; 2]>`.

Параметры: `parameters: &codec::Parameters`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 12965: `aac_audio_specific_config_from_stream_info`
Контекст: `free`.

Сигнатура: `fn aac_audio_specific_config_from_stream_info(info: &InputStreamInfo) -> Option<[u8; 2]>`.

Параметры: `info: &InputStreamInfo`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 12969: `aac_audio_specific_config_from_stream_values`
Контекст: `free`.

Сигнатура: `fn aac_audio_specific_config_from_stream_values( sample_rate: u32, channels: Option<u8>, profile: Option<i32>, ) -> Option<[u8; 2]>`.

Параметры: `sample_rate: u32, channels: Option<u8>, profile: Option<i32>,`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 12987: `aac_audio_specific_config_from_parts`
Контекст: `free`.

Сигнатура: `fn aac_audio_specific_config_from_parts( audio_object_type: u8, sampling_frequency_index: u8, channel_configuration: u8, ) -> Option<[u8; 2]>`.

Параметры: `audio_object_type: u8, sampling_frequency_index: u8, channel_configuration: u8,`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 13006: `aac_sampling_frequency_index`
Контекст: `free`.

Сигнатура: `fn aac_sampling_frequency_index(sample_rate: u32) -> Option<u8>`.

Параметры: `sample_rate: u32`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 13025: `aac_audio_object_type_from_profile`
Контекст: `free`.

Сигнатура: `fn aac_audio_object_type_from_profile(profile: Option<i32>) -> u8`.

Параметры: `profile: Option<i32>`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 13034: `g711_passthrough_duration`
Контекст: `free`.

Сигнатура: `fn g711_passthrough_duration( data_len: usize, packet_duration: i64, input_time_base: Rational, estimated_duration: i64, sample_rate: Option<u32>, ) -> Option<Duration>`.

Параметры: `data_len: usize, packet_duration: i64, input_time_base: Rational, estimated_duration: i64, sample_rate: Option<u32>,`.

Назначение: Audio/codec helper: обслуживает AAC/G.711 compatibility, transcoding, bitstream filters или generated audio packet timestamps.

### line 13059: `h264_sample_bytes`
Контекст: `free`.

Сигнатура: `fn h264_sample_bytes( data: &[u8], parameter_sets: &[Vec<u8>], keyframe: bool, ) -> Option<bytes::Bytes>`.

Параметры: `data: &[u8], parameter_sets: &[Vec<u8>], keyframe: bool,`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13091: `hevc_sample_bytes`
Контекст: `free`.

Сигнатура: `fn hevc_sample_bytes( data: &[u8], parameter_sets: &[Vec<u8>], keyframe: bool, ) -> Option<bytes::Bytes>`.

Параметры: `data: &[u8], parameter_sets: &[Vec<u8>], keyframe: bool,`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13118: `repair_output_hevc_extradata`
Контекст: `free`.

Сигнатура: `fn repair_output_hevc_extradata( octx: &mut format::context::Output, output_stream_index: usize, packet_data: &[u8], ) -> Result<Option<bool>, String>`.

Параметры: `octx: &mut format::context::Output, output_stream_index: usize, packet_data: &[u8],`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13137: `repair_h264_parameters_extradata`
Контекст: `free`.

Сигнатура: `fn repair_h264_parameters_extradata( parameters: &mut codec::Parameters, packet_data: &[u8], ) -> Result<Option<bool>, String>`.

Параметры: `parameters: &mut codec::Parameters, packet_data: &[u8],`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13173: `repair_hevc_parameters_extradata`
Контекст: `free`.

Сигнатура: `fn repair_hevc_parameters_extradata( parameters: &mut codec::Parameters, packet_data: &[u8], ) -> Result<Option<bool>, String>`.

Параметры: `parameters: &mut codec::Parameters, packet_data: &[u8],`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13213: `output_hevc_extradata_needs_packet_repair`
Контекст: `free`.

Сигнатура: `fn output_hevc_extradata_needs_packet_repair( octx: &mut format::context::Output, output_stream_index: usize, ) -> Result<bool, String>`.

Параметры: `octx: &mut format::context::Output, output_stream_index: usize,`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13273: `hevc_extradata_needs_packet_repair`
Контекст: `free`.

Сигнатура: `fn hevc_extradata_needs_packet_repair(extradata: &[u8]) -> bool`.

Параметры: `extradata: &[u8]`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13285: `hevc_hvcc_needs_packet_repair`
Контекст: `free`.

Сигнатура: `fn hevc_hvcc_needs_packet_repair(hvcc: &[u8]) -> bool`.

Параметры: `hvcc: &[u8]`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13333: `hevc_annex_b_needs_packet_repair`
Контекст: `free`.

Сигнатура: `fn hevc_annex_b_needs_packet_repair(data: &[u8]) -> bool`.

Параметры: `data: &[u8]`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13364: `repair_hevc_extradata_parameter_sets`
Контекст: `free`.

Сигнатура: `fn repair_hevc_extradata_parameter_sets( extradata: &[u8], packet_sets: &[(u8, Vec<u8>)], ) -> Option<HevcExtradataRepair>`.

Параметры: `extradata: &[u8], packet_sets: &[(u8, Vec<u8>)],`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13379: `repair_hevc_hvcc_parameter_sets`
Контекст: `free`.

Сигнатура: `fn repair_hevc_hvcc_parameter_sets( hvcc: &[u8], packet_sets: &[(u8, Vec<u8>)], ) -> Option<HevcExtradataRepair>`.

Параметры: `hvcc: &[u8], packet_sets: &[(u8, Vec<u8>)],`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13452: `repair_hevc_annex_b_parameter_sets`
Контекст: `free`.

Сигнатура: `fn repair_hevc_annex_b_parameter_sets( data: &[u8], packet_sets: &[(u8, Vec<u8>)], ) -> Option<HevcExtradataRepair>`.

Параметры: `data: &[u8], packet_sets: &[(u8, Vec<u8>)],`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13515: `read_hvcc_nal`
Контекст: `free`.

Сигнатура: `fn read_hvcc_nal(data: &[u8], pos: &mut usize) -> Option<Vec<u8>>`.

Параметры: `data: &[u8], pos: &mut usize`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13532: `hevc_packet_parameter_sets`
Контекст: `free`.

Сигнатура: `fn hevc_packet_parameter_sets(data: &[u8]) -> Vec<(u8, Vec<u8>)>`.

Параметры: `data: &[u8]`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13556: `hevc_packet_nals`
Контекст: `free`.

Сигнатура: `fn hevc_packet_nals(data: &[u8]) -> Vec<Vec<u8>>`.

Параметры: `data: &[u8]`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13576: `annex_b_sample`
Контекст: `free`.

Сигнатура: `fn annex_b_sample(nals: &[Vec<u8>]) -> Vec<u8>`.

Параметры: `nals: &[Vec<u8>]`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13587: `length_prefixed_nals`
Контекст: `free`.

Сигнатура: `fn length_prefixed_nals(data: &[u8], length_size: usize) -> Option<Vec<Vec<u8>>>`.

Параметры: `data: &[u8], length_size: usize`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13619: `hevc_nal_type`
Контекст: `free`.

Сигнатура: `fn hevc_nal_type(nal: &[u8]) -> Option<u8>`.

Параметры: `nal: &[u8]`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13623: `has_annex_b_start_code`
Контекст: `free`.

Сигнатура: `fn has_annex_b_start_code(data: &[u8]) -> bool`.

Параметры: `data: &[u8]`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13627: `avcc_to_annex_b`
Контекст: `free`.

Сигнатура: `fn avcc_to_annex_b(data: &[u8]) -> Option<Vec<u8>>`.

Параметры: `data: &[u8]`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13654: `h264_parameter_sets`
Контекст: `free`.

Сигнатура: `fn h264_parameter_sets(stream: &ffmpeg::format::stream::Stream<'_>) -> Vec<Vec<u8>>`.

Параметры: `stream: &ffmpeg::format::stream::Stream<'_>`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13675: `h264_encoder_parameter_sets`
Контекст: `free`.

Сигнатура: `fn h264_encoder_parameter_sets(encoder: &ffmpeg::codec::encoder::video::Encoder) -> Vec<Vec<u8>>`.

Параметры: `encoder: &ffmpeg::codec::encoder::video::Encoder`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13694: `hevc_parameter_sets`
Контекст: `free`.

Сигнатура: `fn hevc_parameter_sets(stream: &ffmpeg::format::stream::Stream<'_>) -> Vec<Vec<u8>>`.

Параметры: `stream: &ffmpeg::format::stream::Stream<'_>`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13715: `hvcc_parameter_sets`
Контекст: `free`.

Сигнатура: `fn hvcc_parameter_sets(data: &[u8]) -> Vec<Vec<u8>>`.

Параметры: `data: &[u8]`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13751: `avcc_parameter_sets`
Контекст: `free`.

Сигнатура: `fn avcc_parameter_sets(data: &[u8]) -> Vec<Vec<u8>>`.

Параметры: `data: &[u8]`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13784: `h264_packet_parameter_sets`
Контекст: `free`.

Сигнатура: `fn h264_packet_parameter_sets(data: &[u8]) -> Vec<(u8, Vec<u8>)>`.

Параметры: `data: &[u8]`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13808: `h264_avcc_from_parameter_sets`
Контекст: `free`.

Сигнатура: `fn h264_avcc_from_parameter_sets(packet_sets: &[(u8, Vec<u8>)]) -> Option<Vec<u8>>`.

Параметры: `packet_sets: &[(u8, Vec<u8>)]`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13835: `h264_packet_nals`
Контекст: `free`.

Сигнатура: `fn h264_packet_nals(data: &[u8]) -> Vec<Vec<u8>>`.

Параметры: `data: &[u8]`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13855: `h264_nal_type`
Контекст: `free`.

Сигнатура: `fn h264_nal_type(nal: &[u8]) -> Option<u8>`.

Параметры: `nal: &[u8]`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13859: `read_avcc_nal`
Контекст: `free`.

Сигнатура: `fn read_avcc_nal(data: &[u8], pos: &mut usize) -> Option<Vec<u8>>`.

Параметры: `data: &[u8], pos: &mut usize`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13876: `annex_b_parameter_sets`
Контекст: `free`.

Сигнатура: `fn annex_b_parameter_sets(data: &[u8]) -> Vec<Vec<u8>>`.

Параметры: `data: &[u8]`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13887: `h264_sample_has_parameter_sets`
Контекст: `free`.

Сигнатура: `fn h264_sample_has_parameter_sets(sample: &[u8]) -> bool`.

Параметры: `sample: &[u8]`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13895: `hevc_sample_has_parameter_sets`
Контекст: `free`.

Сигнатура: `fn hevc_sample_has_parameter_sets(sample: &[u8]) -> bool`.

Параметры: `sample: &[u8]`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13915: `annex_b_hevc_parameter_sets`
Контекст: `free`.

Сигнатура: `fn annex_b_hevc_parameter_sets(data: &[u8]) -> Vec<Vec<u8>>`.

Параметры: `data: &[u8]`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13926: `split_annex_b_nals`
Контекст: `free`.

Сигнатура: `fn split_annex_b_nals(data: &[u8]) -> Vec<Vec<u8>>`.

Параметры: `data: &[u8]`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13946: `find_annex_b_start_code`
Контекст: `free`.

Сигнатура: `fn find_annex_b_start_code(data: &[u8], start: usize) -> Option<(usize, usize)>`.

Параметры: `data: &[u8], start: usize`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13964: `parameter_sets_size`
Контекст: `free`.

Сигнатура: `fn parameter_sets_size(parameter_sets: &[Vec<u8>]) -> usize`.

Параметры: `parameter_sets: &[Vec<u8>]`.

Назначение: Video codec helper: извлекает, проверяет или чинит H.264/H.265 parameter sets/extradata/sample payloads для HLS/WebRTC/MP4.

### line 13971: `sample_duration`
Контекст: `free`.

Сигнатура: `fn sample_duration( packet_duration: i64, input_time_base: Rational, estimated_duration: i64, ) -> Duration`.

Параметры: `packet_duration: i64, input_time_base: Rational, estimated_duration: i64,`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 13984: `duration_from_next_dts`
Контекст: `free`.

Сигнатура: `fn duration_from_next_dts( previous_dts: Option<i64>, current_dts: Option<i64>, fallback: i64, ) -> i64`.

Параметры: `previous_dts: Option<i64>, current_dts: Option<i64>, fallback: i64,`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 13998: `duration_from_next_dts_with_limits`
Контекст: `free`.

Сигнатура: `fn duration_from_next_dts_with_limits( previous_dts: Option<i64>, current_dts: Option<i64>, fallback: i64, max_multiplier: i64, max_duration: Option<i64>, ) -> i64`.

Параметры: `previous_dts: Option<i64>, current_dts: Option<i64>, fallback: i64, max_multiplier: i64, max_duration: Option<i64>,`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 14020: `unwrap_dts`
Контекст: `free`.

Сигнатура: `fn unwrap_dts(raw_dts: i64, state: &mut TimestampState) -> i64`.

Параметры: `raw_dts: i64, state: &mut TimestampState`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 14037: `unwrap_pts`
Контекст: `free`.

Сигнатура: `fn unwrap_pts(raw_pts: i64, wrap_offset: i64, unwrapped_dts: i64) -> i64`.

Параметры: `raw_pts: i64, wrap_offset: i64, unwrapped_dts: i64`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 14047: `set_output_codec_tag`
Контекст: `free`.

Сигнатура: `fn set_output_codec_tag(ost: &mut ffmpeg::format::stream::StreamMut<'_>, codec_id: codec::Id)`.

Параметры: `ost: &mut ffmpeg::format::stream::StreamMut<'_>, codec_id: codec::Id`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 14060: `output_context`
Контекст: `free`.

Сигнатура: `fn output_context( config: &IngestConfig, ) -> Result<(format::context::Output, Dictionary<'_>), String>`.

Параметры: `config: &IngestConfig,`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 14119: `format_segment_duration`
Контекст: `free`.

Сигнатура: `fn format_segment_duration(duration: f64) -> String`.

Параметры: `duration: f64`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 14134: `non_empty_value`
Контекст: `free`.

Сигнатура: `fn non_empty_value(value: &str) -> Option<String>`.

Параметры: `value: &str`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 14144: `ingest_thread_name`
Контекст: `free`.

Сигнатура: `fn ingest_thread_name(camera_name: &str) -> String`.

Параметры: `camera_name: &str`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 14157: `take_ascii_prefix`
Контекст: `free`.

Сигнатура: `fn take_ascii_prefix(value: &str, max_len: usize) -> &str`.

Параметры: `value: &str, max_len: usize`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 14174: `add_elapsed_ns`
Контекст: `free`.

Сигнатура: `fn add_elapsed_ns(counter: &AtomicU64, start: Instant)`.

Параметры: `counter: &AtomicU64, start: Instant`.

Назначение: Metrics helper: обновляет atomic counters/maxima или собирает timing/stage accounting для Dashboard/API.

### line 14178: `direct_output_write_cpu_profile_enabled`
Контекст: `free`.

Сигнатура: `fn direct_output_write_cpu_profile_enabled(call_count: u64) -> bool`.

Параметры: `call_count: u64`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 14182: `native_stage_cpu_profile_enabled`
Контекст: `free`.

Сигнатура: `fn native_stage_cpu_profile_enabled(sample_count: u64) -> bool`.

Параметры: `sample_count: u64`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 14193: `native_io_gateway_config`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_config() -> NativeIoGatewayConfig`.

Параметры: `нет`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 14247: `native_io_gateway_env_config`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_env_config() -> NativeIoGatewayConfig`.

Параметры: `нет`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 14284: `native_io_gateway_store_config`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_store_config(config: NativeIoGatewayConfig)`.

Параметры: `config: NativeIoGatewayConfig`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 14299: `native_io_gateway_store_weights`
Контекст: `free`.

Сигнатура: `fn native_io_gateway_store_weights( archive_write_weight: usize, archive_commit_weight: usize, index_write_weight: usize, delete_file_weight: usize, delete_dir_weight: usize, repair_background_weight: usize, )`.

Параметры: `archive_write_weight: usize, archive_commit_weight: usize, index_write_weight: usize, delete_file_weight: usize, delete_dir_weight: usize, repair_background_weight: usize,`.

Назначение: NativeIoGateway helper: управляет permit/queue/priority/bytes accounting для IO-классов и volume-level backpressure.

### line 14316: `u64_to_usize`
Контекст: `free`.

Сигнатура: `fn u64_to_usize(value: u64) -> usize`.

Параметры: `value: u64`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 14320: `env_usize`
Контекст: `free`.

Сигнатура: `fn env_usize(name: &str, default: usize) -> usize`.

Параметры: `name: &str, default: usize`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 14327: `env_truthy`
Контекст: `free`.

Сигнатура: `fn env_truthy(name: &str) -> bool`.

Параметры: `name: &str`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 14338: `thread_cpu_time_ns`
Контекст: `free`.

Сигнатура: `fn thread_cpu_time_ns() -> Option<u64>`.

Параметры: `нет`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 14358: `thread_cpu_time_ns`
Контекст: `free`.

Сигнатура: `fn thread_cpu_time_ns() -> Option<u64>`.

Параметры: `нет`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 14368: `Drop for CpuElapsedCounter::drop`
Контекст: `Drop for CpuElapsedCounter`.

Сигнатура: `fn drop(&mut self)`.

Параметры: `&mut self`.

Назначение: Метод enum/struct lifecycle: преобразует mode/state, возвращает строковое представление или освобождает native resource.

### line 14373: `native_stage_cpu_counter`
Контекст: `free`.

Сигнатура: `fn native_stage_cpu_counter<'a>( counter: &'a AtomicU64, stats: &IngestStats, ) -> CpuElapsedCounter<'a>`.

Параметры: `counter: &'a AtomicU64, stats: &IngestStats,`.

Назначение: Metrics helper: обновляет atomic counters/maxima или собирает timing/stage accounting для Dashboard/API.

### line 14383: `native_stage_cpu_start`
Контекст: `free`.

Сигнатура: `fn native_stage_cpu_start(stats: &IngestStats) -> Option<u64>`.

Параметры: `stats: &IngestStats`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 14391: `add_native_stage_cpu_ns`
Контекст: `free`.

Сигнатура: `fn add_native_stage_cpu_ns(counter: &AtomicU64, start: Option<u64>)`.

Параметры: `counter: &AtomicU64, start: Option<u64>`.

Назначение: Metrics helper: обновляет atomic counters/maxima или собирает timing/stage accounting для Dashboard/API.

### line 14403: `Drop for ElapsedCounter::drop`
Контекст: `Drop for ElapsedCounter`.

Сигнатура: `fn drop(&mut self)`.

Параметры: `&mut self`.

Назначение: Метод enum/struct lifecycle: преобразует mode/state, возвращает строковое представление или освобождает native resource.

### line 14408: `elapsed_counter`
Контекст: `free`.

Сигнатура: `fn elapsed_counter(counter: &AtomicU64) -> ElapsedCounter<'_>`.

Параметры: `counter: &AtomicU64`.

Назначение: Metrics helper: обновляет atomic counters/maxima или собирает timing/stage accounting для Dashboard/API.

### line 14415: `update_atomic_max`
Контекст: `free`.

Сигнатура: `fn update_atomic_max(counter: &AtomicU64, value: u64)`.

Параметры: `counter: &AtomicU64, value: u64`.

Назначение: Metrics helper: обновляет atomic counters/maxima или собирает timing/stage accounting для Dashboard/API.

### line 14426: `duration_to_ns`
Контекст: `free`.

Сигнатура: `fn duration_to_ns(duration: Duration) -> u64`.

Параметры: `duration: Duration`.

Назначение: Timestamp/duration helper: нормализует RTP/FFmpeg timestamps, packet durations, gaps и monotonicity constraints.

### line 14430: `unix_epoch_ms`
Контекст: `free`.

Сигнатура: `fn unix_epoch_ms() -> u64`.

Параметры: `нет`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 14438: `native_thread_id`
Контекст: `free`.

Сигнатура: `fn native_thread_id() -> i64`.

Параметры: `нет`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 14443: `native_thread_id`
Контекст: `free`.

Сигнатура: `fn native_thread_id() -> i64`.

Параметры: `нет`.

Назначение: Внутренняя helper-функция native NIF файла; используется соседними ingest/archive/export/storage путями внутри `lib.rs`.

### line 14453: `tests::native_io_gateway_test_config`
Контекст: `tests`.

Сигнатура: `fn native_io_gateway_test_config() -> NativeIoGatewayConfig`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 14467: `tests::native_io_gateway_weights_archive_writes_over_metadata_waiters`
Контекст: `tests`.

Сигнатура: `fn native_io_gateway_weights_archive_writes_over_metadata_waiters()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 14513: `tests::native_io_gateway_weighted_priority_does_not_starve_index_writes`
Контекст: `tests`.

Сигнатура: `fn native_io_gateway_weighted_priority_does_not_starve_index_writes()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 14566: `tests::native_io_gateway_commit_waiters_do_not_block_archive_writes`
Контекст: `tests`.

Сигнатура: `fn native_io_gateway_commit_waiters_do_not_block_archive_writes()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 14588: `tests::native_io_gateway_archive_commit_uses_bounded_metadata_budget`
Контекст: `tests`.

Сигнатура: `fn native_io_gateway_archive_commit_uses_bounded_metadata_budget()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 14597: `tests::native_io_gateway_queue_limits_are_opt_in_backpressure`
Контекст: `tests`.

Сигнатура: `fn native_io_gateway_queue_limits_are_opt_in_backpressure()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 14651: `tests::native_io_gateway_live_config_wakes_and_reloads_waiters`
Контекст: `tests`.

Сигнатура: `fn native_io_gateway_live_config_wakes_and_reloads_waiters()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 14714: `tests::native_io_gateway_try_acquire_does_not_block_or_queue_when_busy`
Контекст: `tests`.

Сигнатура: `fn native_io_gateway_try_acquire_does_not_block_or_queue_when_busy()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 14772: `tests::native_io_gateway_delete_classes_are_lower_weight_than_archive_writes`
Контекст: `tests`.

Сигнатура: `fn native_io_gateway_delete_classes_are_lower_weight_than_archive_writes()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 14827: `tests::ingest_output_modes_include_archive_canaries`
Контекст: `tests`.

Сигнатура: `fn ingest_output_modes_include_archive_canaries()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 14849: `tests::sane_duration_replaces_invalid_and_oversized_values`
Контекст: `tests`.

Сигнатура: `fn sane_duration_replaces_invalid_and_oversized_values()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 14857: `tests::direct_archive_fragment_mode_defaults_to_one_fragment_per_segment`
Контекст: `tests`.

Сигнатура: `fn direct_archive_fragment_mode_defaults_to_one_fragment_per_segment()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 14873: `tests::direct_archive_fragment_mode_keeps_keyframe_fragments_as_explicit_opt_out`
Контекст: `tests`.

Сигнатура: `fn direct_archive_fragment_mode_keeps_keyframe_fragments_as_explicit_opt_out()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 14881: `tests::direct_archive_fragment_mode_canary_uses_one_fragment_per_segment`
Контекст: `tests`.

Сигнатура: `fn direct_archive_fragment_mode_canary_uses_one_fragment_per_segment()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 14893: `tests::direct_archive_video_timeline_repair_mode_controls_patch_pass`
Контекст: `tests`.

Сигнатура: `fn direct_archive_video_timeline_repair_mode_controls_patch_pass()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 14965: `tests::direct_archive_sane_duration_rejects_short_hls_freeze_gaps`
Контекст: `tests`.

Сигнатура: `fn direct_archive_sane_duration_rejects_short_hls_freeze_gaps()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 14981: `tests::direct_archive_video_duration_cap_rejects_bad_frame_rate_fallbacks`
Контекст: `tests`.

Сигнатура: `fn direct_archive_video_duration_cap_rejects_bad_frame_rate_fallbacks()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 14996: `tests::direct_archive_video_duration_rejects_dozen_frame_freezes`
Контекст: `tests`.

Сигнатура: `fn direct_archive_video_duration_rejects_dozen_frame_freezes()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15009: `tests::direct_archive_video_cap_uses_codec_when_medium_is_missing`
Контекст: `tests`.

Сигнатура: `fn direct_archive_video_cap_uses_codec_when_medium_is_missing()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15029: `tests::direct_archive_aac_copy_duration_keeps_regular_frames`
Контекст: `tests`.

Сигнатура: `fn direct_archive_aac_copy_duration_keeps_regular_frames()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15046: `tests::direct_archive_aac_copy_duration_clamps_sparse_timestamp_gaps`
Контекст: `tests`.

Сигнатура: `fn direct_archive_aac_copy_duration_clamps_sparse_timestamp_gaps()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15060: `tests::direct_archive_reorder_watermark_uses_common_timebase`
Контекст: `tests`.

Сигнатура: `fn direct_archive_reorder_watermark_uses_common_timebase()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15088: `tests::direct_archive_ready_packets_are_ordered_by_wall_clock_dts`
Контекст: `tests`.

Сигнатура: `fn direct_archive_ready_packets_are_ordered_by_wall_clock_dts()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15130: `tests::direct_archive_ready_packets_put_audio_first_for_equal_dts`
Контекст: `tests`.

Сигнатура: `fn direct_archive_ready_packets_put_audio_first_for_equal_dts()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15169: `tests::direct_archive_fast_interleave_gap_keeps_small_audio_video_jitter_fast`
Контекст: `tests`.

Сигнатура: `fn direct_archive_fast_interleave_gap_keeps_small_audio_video_jitter_fast()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15188: `tests::direct_archive_fast_interleave_gap_triggers_reorder_fallback_for_bursts`
Контекст: `tests`.

Сигнатура: `fn direct_archive_fast_interleave_gap_triggers_reorder_fallback_for_bursts()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15207: `tests::direct_archive_reorder_start_waits_for_all_streams`
Контекст: `tests`.

Сигнатура: `fn direct_archive_reorder_start_waits_for_all_streams()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15213: `tests::duration_from_next_dts_prefers_observed_delta`
Контекст: `tests`.

Сигнатура: `fn duration_from_next_dts_prefers_observed_delta()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15226: `tests::direct_archive_duration_from_next_dts_clamps_short_hls_freeze_gap`
Контекст: `tests`.

Сигнатура: `fn direct_archive_duration_from_next_dts_clamps_short_hls_freeze_gap()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15250: `tests::direct_archive_timestamp_chain_clamps_duration_backed_video_gap`
Контекст: `tests`.

Сигнатура: `fn direct_archive_timestamp_chain_clamps_duration_backed_video_gap()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15302: `tests::direct_archive_video_cap_clamps_gap_even_when_packet_duration_is_huge`
Контекст: `tests`.

Сигнатура: `fn direct_archive_video_cap_clamps_gap_even_when_packet_duration_is_huge()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15323: `tests::direct_archive_movenc_guard_removes_negative_next_dts_inputs`
Контекст: `tests`.

Сигнатура: `fn direct_archive_movenc_guard_removes_negative_next_dts_inputs()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15337: `tests::direct_archive_movenc_guard_keeps_pts_not_behind_dts`
Контекст: `tests`.

Сигнатура: `fn direct_archive_movenc_guard_keeps_pts_not_behind_dts()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15351: `tests::jpeg_preview_dimensions_scale_to_thumbnail_width`
Контекст: `tests`.

Сигнатура: `fn jpeg_preview_dimensions_scale_to_thumbnail_width()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15361: `tests::jpeg_preview_dimensions_keeps_original_size_when_width_is_zero`
Контекст: `tests`.

Сигнатура: `fn jpeg_preview_dimensions_keeps_original_size_when_width_is_zero()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15369: `tests::jpeg_preview_dimensions_reject_zero_dimensions`
Контекст: `tests`.

Сигнатура: `fn jpeg_preview_dimensions_reject_zero_dimensions()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15381: `tests::duration_limit_ticks_uses_output_time_base`
Контекст: `tests`.

Сигнатура: `fn duration_limit_ticks_uses_output_time_base()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15391: `tests::direct_archive_duration_is_relative_to_segment_start`
Контекст: `tests`.

Сигнатура: `fn direct_archive_duration_is_relative_to_segment_start()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15424: `tests::patch_direct_archive_tfdt_updates_fragment_decode_time`
Контекст: `tests`.

Сигнатура: `fn patch_direct_archive_tfdt_updates_fragment_decode_time()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15450: `tests::patch_direct_archive_tfdt_preserves_fragment_offsets`
Контекст: `tests`.

Сигнатура: `fn patch_direct_archive_tfdt_preserves_fragment_offsets()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15485: `tests::patch_direct_archive_mfhd_sequence_updates_fragments`
Контекст: `tests`.

Сигнатура: `fn patch_direct_archive_mfhd_sequence_updates_fragments()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15522: `tests::patch_direct_archive_continuous_timeline_advances_across_files`
Контекст: `tests`.

Сигнатура: `fn patch_direct_archive_continuous_timeline_advances_across_files()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15588: `tests::patch_direct_archive_continuous_timeline_aligns_tracks_to_common_duration`
Контекст: `tests`.

Сигнатура: `fn patch_direct_archive_continuous_timeline_aligns_tracks_to_common_duration()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15666: `tests::patch_direct_archive_video_timeline_caps_first_fragment_duration`
Контекст: `tests`.

Сигнатура: `fn patch_direct_archive_video_timeline_caps_first_fragment_duration()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15704: `tests::patch_direct_archive_video_timeline_repairs_tiny_fragment_durations`
Контекст: `tests`.

Сигнатура: `fn patch_direct_archive_video_timeline_repairs_tiny_fragment_durations()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15735: `tests::tfdt_moof_for_test`
Контекст: `tests`.

Сигнатура: `fn tfdt_moof_for_test(track_id: u32, base_decode_time: u64) -> Vec<u8>`.

Параметры: `track_id: u32, base_decode_time: u64`.

Назначение: Вспомогательная функция тестов: строит synthetic input/MP4/sample/config данные для unit-тестов этого файла.

### line 15746: `tests::mfhd_moof_for_test`
Контекст: `tests`.

Сигнатура: `fn mfhd_moof_for_test(sequence_number: u32) -> Vec<u8>`.

Параметры: `sequence_number: u32`.

Назначение: Вспомогательная функция тестов: строит synthetic input/MP4/sample/config данные для unit-тестов этого файла.

### line 15752: `tests::continuous_timeline_moov_for_test`
Контекст: `tests`.

Сигнатура: `fn continuous_timeline_moov_for_test(tracks: &[(u32, u32)]) -> Vec<u8>`.

Параметры: `tracks: &[(u32, u32)]`.

Назначение: Вспомогательная функция тестов: строит synthetic input/MP4/sample/config данные для unit-тестов этого файла.

### line 15777: `tests::continuous_timeline_moof_for_test`
Контекст: `tests`.

Сигнатура: `fn continuous_timeline_moof_for_test( sequence_number: u32, track_id: u32, base_decode_time: u64, default_sample_duration: u32, sample_durations: &[u32], ) -> Vec<u8>`.

Параметры: `sequence_number: u32, track_id: u32, base_decode_time: u64, default_sample_duration: u32, sample_durations: &[u32],`.

Назначение: Вспомогательная функция тестов: строит synthetic input/MP4/sample/config данные для unit-тестов этого файла.

### line 15806: `tests::video_timeline_moof_for_test`
Контекст: `tests`.

Сигнатура: `fn video_timeline_moof_for_test( track_id: u32, base_decode_time: u64, default_sample_duration: u32, sample_durations: &[u32], ) -> Vec<u8>`.

Параметры: `track_id: u32, base_decode_time: u64, default_sample_duration: u32, sample_durations: &[u32],`.

Назначение: Вспомогательная функция тестов: строит synthetic input/MP4/sample/config данные для unit-тестов этого файла.

### line 15830: `tests::tfdt_values_for_test`
Контекст: `tests`.

Сигнатура: `fn tfdt_values_for_test(bytes: &[u8]) -> Vec<u64>`.

Параметры: `bytes: &[u8]`.

Назначение: Вспомогательная функция тестов: строит synthetic input/MP4/sample/config данные для unit-тестов этого файла.

### line 15847: `tests::mfhd_values_for_test`
Контекст: `tests`.

Сигнатура: `fn mfhd_values_for_test(bytes: &[u8]) -> Vec<u32>`.

Параметры: `bytes: &[u8]`.

Назначение: Вспомогательная функция тестов: строит synthetic input/MP4/sample/config данные для unit-тестов этого файла.

### line 15864: `tests::tfhd_default_durations_for_test`
Контекст: `tests`.

Сигнатура: `fn tfhd_default_durations_for_test(bytes: &[u8]) -> Vec<u32>`.

Параметры: `bytes: &[u8]`.

Назначение: Вспомогательная функция тестов: строит synthetic input/MP4/sample/config данные для unit-тестов этого файла.

### line 15881: `tests::trun_sample_durations_for_test`
Контекст: `tests`.

Сигнатура: `fn trun_sample_durations_for_test(bytes: &[u8]) -> Vec<Vec<u32>>`.

Параметры: `bytes: &[u8]`.

Назначение: Вспомогательная функция тестов: строит synthetic input/MP4/sample/config данные для unit-тестов этого файла.

### line 15905: `tests::mp4_box_for_test`
Контекст: `tests`.

Сигнатура: `fn mp4_box_for_test(kind: &[u8; 4], payload: &[u8]) -> Vec<u8>`.

Параметры: `kind: &[u8; 4], payload: &[u8]`.

Назначение: Вспомогательная функция тестов: строит synthetic input/MP4/sample/config данные для unit-тестов этого файла.

### line 15914: `tests::g711_duration_uses_packet_duration_when_available`
Контекст: `tests`.

Сигнатура: `fn g711_duration_uses_packet_duration_when_available()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15922: `tests::g711_duration_falls_back_to_payload_size_for_generated_duration`
Контекст: `tests`.

Сигнатура: `fn g711_duration_falls_back_to_payload_size_for_generated_duration()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15930: `tests::g711_duration_rejects_non_8khz_passthrough`
Контекст: `tests`.

Сигнатура: `fn g711_duration_rejects_non_8khz_passthrough()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15938: `tests::hls_audio_compatibility_excludes_g711_passthrough_codecs`
Контекст: `tests`.

Сигнатура: `fn hls_audio_compatibility_excludes_g711_passthrough_codecs()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15946: `tests::fmp4_header_readiness_only_requires_dimensions_for_video`
Контекст: `tests`.

Сигнатура: `fn fmp4_header_readiness_only_requires_dimensions_for_video()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15961: `tests::direct_archive_aac_template_requires_extradata_but_not_dimensions`
Контекст: `tests`.

Сигнатура: `fn direct_archive_aac_template_requires_extradata_but_not_dimensions()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 15989: `tests::copied_aac_output_time_base_uses_sample_rate`
Контекст: `tests`.

Сигнатура: `fn copied_aac_output_time_base_uses_sample_rate()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16012: `tests::generated_audio_packets_get_contiguous_timestamps`
Контекст: `tests`.

Сигнатура: `fn generated_audio_packets_get_contiguous_timestamps()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16032: `tests::hls_aac_transcode_uses_ios_friendly_sample_rate`
Контекст: `tests`.

Сигнатура: `fn hls_aac_transcode_uses_ios_friendly_sample_rate()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16037: `tests::audio_filter_uses_real_input_sample_rate_when_available`
Контекст: `tests`.

Сигнатура: `fn audio_filter_uses_real_input_sample_rate_when_available()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16064: `tests::aac_filter_spec_resamples_to_ios_friendly_rate`
Контекст: `tests`.

Сигнатура: `fn aac_filter_spec_resamples_to_ios_friendly_rate()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16076: `tests::aac_audio_specific_config_is_derived_from_adts_header`
Контекст: `tests`.

Сигнатура: `fn aac_audio_specific_config_is_derived_from_adts_header()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16091: `tests::aac_audio_specific_config_rejects_non_adts_payloads`
Контекст: `tests`.

Сигнатура: `fn aac_audio_specific_config_rejects_non_adts_payloads()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16104: `tests::aac_audio_specific_config_is_derived_from_stream_values`
Контекст: `tests`.

Сигнатура: `fn aac_audio_specific_config_is_derived_from_stream_values()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16132: `tests::aac_audio_specific_config_falls_back_to_stream_info`
Контекст: `tests`.

Сигнатура: `fn aac_audio_specific_config_falls_back_to_stream_info()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16149: `tests::aac_audio_specific_config_falls_back_to_parameters`
Контекст: `tests`.

Сигнатура: `fn aac_audio_specific_config_falls_back_to_parameters()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16164: `tests::codec_extradata_merge_copies_missing_candidate_data`
Контекст: `tests`.

Сигнатура: `fn codec_extradata_merge_copies_missing_candidate_data()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16185: `tests::http_source_detects_http_and_https_case_insensitively`
Контекст: `tests`.

Сигнатура: `fn http_source_detects_http_and_https_case_insensitively()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16193: `tests::hls_playlist_source_detects_m3u8_with_query_or_fragment`
Контекст: `tests`.

Сигнатура: `fn hls_playlist_source_detects_m3u8_with_query_or_fragment()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16205: `tests::static_jpeg_source_path_detects_local_jpeg_sources`
Контекст: `tests`.

Сигнатура: `fn static_jpeg_source_path_detects_local_jpeg_sources()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16221: `tests::static_image_video_dimensions_are_even_for_h264`
Контекст: `tests`.

Сигнатура: `fn static_image_video_dimensions_are_even_for_h264()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16231: `tests::static_image_frame_plan_uses_short_samples_inside_segment`
Контекст: `tests`.

Сигнатура: `fn static_image_frame_plan_uses_short_samples_inside_segment()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16247: `tests::hls_playlist_source_uses_shorter_stall_timeout`
Контекст: `tests`.

Сигнатура: `fn hls_playlist_source_uses_shorter_stall_timeout()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16259: `tests::local_tcp_listen_source_uses_push_open_timeout`
Контекст: `tests`.

Сигнатура: `fn local_tcp_listen_source_uses_push_open_timeout()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16280: `tests::hls_http_input_options_use_live_playlist_retries`
Контекст: `tests`.

Сигнатура: `fn hls_http_input_options_use_live_playlist_retries()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16297: `tests::rtsp_input_options_use_explicit_tcp_transport`
Контекст: `tests`.

Сигнатура: `fn rtsp_input_options_use_explicit_tcp_transport()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16308: `tests::rtsp_input_options_can_force_udp_transport`
Контекст: `tests`.

Сигнатура: `fn rtsp_input_options_can_force_udp_transport()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16319: `tests::rtsp_input_options_can_be_extended_from_env_values`
Контекст: `tests`.

Сигнатура: `fn rtsp_input_options_can_be_extended_from_env_values()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16340: `tests::non_rtsp_input_options_do_not_set_rtsp_transport`
Контекст: `tests`.

Сигнатура: `fn non_rtsp_input_options_do_not_set_rtsp_transport()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16349: `tests::rtsp_input_options_disable_audio_media_when_not_copying_audio`
Контекст: `tests`.

Сигнатура: `fn rtsp_input_options_disable_audio_media_when_not_copying_audio()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16359: `tests::rtsp_input_options_snapshot_matches_effective_rtsp_options`
Контекст: `tests`.

Сигнатура: `fn rtsp_input_options_snapshot_matches_effective_rtsp_options()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16372: `tests::rtsp_input_options_keep_audio_media_when_copying_audio`
Контекст: `tests`.

Сигнатура: `fn rtsp_input_options_keep_audio_media_when_copying_audio()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16382: `tests::packet_size_bucket_index_uses_expected_boundaries`
Контекст: `tests`.

Сигнатура: `fn packet_size_bucket_index_uses_expected_boundaries()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16393: `tests::continuous_network_source_detects_live_protocols`
Контекст: `tests`.

Сигнатура: `fn continuous_network_source_detects_live_protocols()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16417: `tests::normalize_packet_timestamps_clamps_large_forward_gaps_for_ingest`
Контекст: `tests`.

Сигнатура: `fn normalize_packet_timestamps_clamps_large_forward_gaps_for_ingest()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16442: `tests::normalize_packet_timestamps_preserves_archive_and_export_gaps_when_clamp_disabled`
Контекст: `tests`.

Сигнатура: `fn normalize_packet_timestamps_preserves_archive_and_export_gaps_when_clamp_disabled()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16467: `tests::normalize_packet_timestamps_stitches_reset_by_frame_duration`
Контекст: `tests`.

Сигнатура: `fn normalize_packet_timestamps_stitches_reset_by_frame_duration()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16494: `tests::normalize_packet_timestamps_keeps_normal_frame_spacing`
Контекст: `tests`.

Сигнатура: `fn normalize_packet_timestamps_keeps_normal_frame_spacing()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16519: `tests::force_monotonic_direct_archive_timestamps_stitches_segment_overlap`
Контекст: `tests`.

Сигнатура: `fn force_monotonic_direct_archive_timestamps_stitches_segment_overlap()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16539: `tests::force_monotonic_direct_archive_timestamps_preserves_forward_gap`
Контекст: `tests`.

Сигнатура: `fn force_monotonic_direct_archive_timestamps_preserves_forward_gap()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16559: `tests::force_monotonic_direct_archive_timestamps_clamps_large_forward_gap`
Контекст: `tests`.

Сигнатура: `fn force_monotonic_direct_archive_timestamps_clamps_large_forward_gap()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16579: `tests::unwrap_dts_preserves_monotonic_timestamps_across_rtp_wrap`
Контекст: `tests`.

Сигнатура: `fn unwrap_dts_preserves_monotonic_timestamps_across_rtp_wrap()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16590: `tests::unwrap_dts_treats_large_forward_jump_as_wrapped_timestamp_window`
Контекст: `tests`.

Сигнатура: `fn unwrap_dts_treats_large_forward_jump_as_wrapped_timestamp_window()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16598: `tests::unwrap_pts_uses_current_wrap_window`
Контекст: `tests`.

Сигнатура: `fn unwrap_pts_uses_current_wrap_window()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16606: `tests::avcc_packets_are_converted_to_annex_b_for_webrtc`
Контекст: `tests`.

Сигнатура: `fn avcc_packets_are_converted_to_annex_b_for_webrtc()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16616: `tests::h264_keyframes_are_prefixed_with_avcc_parameter_sets`
Контекст: `tests`.

Сигнатура: `fn h264_keyframes_are_prefixed_with_avcc_parameter_sets()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16632: `tests::h264_packet_parameter_sets_build_avcc_for_header_probe`
Контекст: `tests`.

Сигнатура: `fn h264_packet_parameter_sets_build_avcc_for_header_probe()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16650: `tests::hevc_keyframe_parameter_sets_repair_short_hvcc_pps`
Контекст: `tests`.

Сигнатура: `fn hevc_keyframe_parameter_sets_repair_short_hvcc_pps()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16681: `tests::hevc_hvcc_short_pps_needs_packet_repair`
Контекст: `tests`.

Сигнатура: `fn hevc_hvcc_short_pps_needs_packet_repair()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16700: `tests::hevc_annex_b_extradata_parameter_sets_repair_short_pps`
Контекст: `tests`.

Сигнатура: `fn hevc_annex_b_extradata_parameter_sets_repair_short_pps()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16728: `tests::hevc_packet_parameter_sets_parse_length_prefixed_samples`
Контекст: `tests`.

Сигнатура: `fn hevc_packet_parameter_sets_parse_length_prefixed_samples()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16747: `tests::hevc_packet_parameter_sets_parse_two_byte_length_prefixes`
Контекст: `tests`.

Сигнатура: `fn hevc_packet_parameter_sets_parse_two_byte_length_prefixes()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16769: `tests::hevc_keyframes_are_prefixed_with_hvcc_parameter_sets`
Контекст: `tests`.

Сигнатура: `fn hevc_keyframes_are_prefixed_with_hvcc_parameter_sets()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16789: `tests::hevc_keyframes_do_not_duplicate_existing_parameter_sets`
Контекст: `tests`.

Сигнатура: `fn hevc_keyframes_do_not_duplicate_existing_parameter_sets()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16814: `tests::hevc_keyframes_with_partial_parameter_sets_are_prefixed`
Контекст: `tests`.

Сигнатура: `fn hevc_keyframes_with_partial_parameter_sets_are_prefixed()`.

Параметры: `нет`.

Назначение: Unit-тест: фиксирует ожидаемое поведение native ingest/direct archive/codec/timestamp/gateway логики.

### line 16834: `tests::length_prefixed_sample`
Контекст: `tests`.

Сигнатура: `fn length_prefixed_sample(nals: &[Vec<u8>]) -> Vec<u8>`.

Параметры: `nals: &[Vec<u8>]`.

Назначение: Вспомогательная функция тестов: строит synthetic input/MP4/sample/config данные для unit-тестов этого файла.

### line 16838: `tests::length_prefixed_sample_with_size`
Контекст: `tests`.

Сигнатура: `fn length_prefixed_sample_with_size(nals: &[Vec<u8>], length_size: usize) -> Vec<u8>`.

Параметры: `nals: &[Vec<u8>], length_size: usize`.

Назначение: Вспомогательная функция тестов: строит synthetic input/MP4/sample/config данные для unit-тестов этого файла.

### line 16850: `tests::annex_b_sample`
Контекст: `tests`.

Сигнатура: `fn annex_b_sample(nals: &[Vec<u8>]) -> Vec<u8>`.

Параметры: `nals: &[Vec<u8>]`.

Назначение: Вспомогательная функция тестов: строит synthetic input/MP4/sample/config данные для unit-тестов этого файла.

### line 16861: `tests::hex_bytes`
Контекст: `tests`.

Сигнатура: `fn hex_bytes(value: &str) -> Vec<u8>`.

Параметры: `value: &str`.

Назначение: Вспомогательная функция тестов: строит synthetic input/MP4/sample/config данные для unit-тестов этого файла.

### line 16875: `tests::ingest_config`
Контекст: `tests`.

Сигнатура: `fn ingest_config(source: &str, rtsp_transport_tcp: bool) -> IngestConfig`.

Параметры: `source: &str, rtsp_transport_tcp: bool`.

Назначение: Вспомогательная функция тестов: строит synthetic input/MP4/sample/config данные для unit-тестов этого файла.
