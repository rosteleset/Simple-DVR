# `native/sesame_dvr_native/src/srt_router.rs`

Файл: `native/sesame_dvr_native/src/srt_router.rs`.

Native SRT router поднимает `srt-tokio` listener, принимает SRT stream id, сопоставляет его с route table, проксирует media payload в локальный TCP endpoint Push ingest и отправляет события/статистику в BEAM.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

### line 38: `RouterStats::new`
Контекст: `RouterStats`.

Сигнатура: `fn new() -> Self`.

Параметры: `нет`.

Назначение: Lifecycle helper для stats/resource: инициализация counters или stop flag при drop resource.

### line 58: `Drop for SrtRouterResource::drop`
Контекст: `Drop for SrtRouterResource`.

Сигнатура: `fn drop(&mut self)`.

Параметры: `&mut self`.

Назначение: Lifecycle helper для stats/resource: инициализация counters или stop flag при drop resource.

### line 84: `register_resource`
Контекст: `free`.

Сигнатура: `pub fn register_resource(env: Env)`.

Параметры: `env: Env`.

Назначение: Public API для `lib.rs` NIF layer: регистрирует resource, запускает/останавливает router, обновляет route table или кодирует stats.

### line 88: `start`
Контекст: `free`.

Сигнатура: `pub fn start(config: SrtRouterConfig) -> Result<ResourceArc<SrtRouterResource>, String>`.

Параметры: `config: SrtRouterConfig`.

Назначение: Public API для `lib.rs` NIF layer: регистрирует resource, запускает/останавливает router, обновляет route table или кодирует stats.

### line 141: `set_routes`
Контекст: `free`.

Сигнатура: `pub fn set_routes( resource: &ResourceArc<SrtRouterResource>, routes: Vec<(String, String, u16)>, ) -> Result<(), String>`.

Параметры: `resource: &ResourceArc<SrtRouterResource>, routes: Vec<(String, String, u16)>,`.

Назначение: Public API для `lib.rs` NIF layer: регистрирует resource, запускает/останавливает router, обновляет route table или кодирует stats.

### line 172: `stop`
Контекст: `free`.

Сигнатура: `pub fn stop(resource: &ResourceArc<SrtRouterResource>, timeout_ms: u64) -> Result<(), String>`.

Параметры: `resource: &ResourceArc<SrtRouterResource>, timeout_ms: u64`.

Назначение: Public API для `lib.rs` NIF layer: регистрирует resource, запускает/останавливает router, обновляет route table или кодирует stats.

### line 200: `stats`
Контекст: `free`.

Сигнатура: `pub fn stats<'a>( env: Env<'a>, resource: &ResourceArc<SrtRouterResource>, ) -> rustler::NifResult<Term<'a>>`.

Параметры: `env: Env<'a>, resource: &ResourceArc<SrtRouterResource>,`.

Назначение: Public API для `lib.rs` NIF layer: регистрирует resource, запускает/останавливает router, обновляет route table или кодирует stats.

### line 231: `run_router`
Контекст: `free`.

Сигнатура: `async fn run_router(bind_addr: String, config: SrtRouterConfig, context: RouterContext)`.

Параметры: `bind_addr: String, config: SrtRouterConfig, context: RouterContext`.

Назначение: Async SRT router worker: принимает SRT connection, проверяет route/active guard и проксирует payload в локальный TCP endpoint.

### line 289: `handle_connection_request`
Контекст: `free`.

Сигнатура: `async fn handle_connection_request(request: srt_tokio::ConnectionRequest, context: RouterContext)`.

Параметры: `request: srt_tokio::ConnectionRequest, context: RouterContext`.

Назначение: Async SRT router worker: принимает SRT connection, проверяет route/active guard и проксирует payload в локальный TCP endpoint.

### line 349: `handle_accepted_connection`
Контекст: `free`.

Сигнатура: `async fn handle_accepted_connection( request: srt_tokio::ConnectionRequest, route: Route, stream_name: &str, peer: &str, context: &RouterContext, ) -> Result<(), String>`.

Параметры: `request: srt_tokio::ConnectionRequest, route: Route, stream_name: &str, peer: &str, context: &RouterContext,`.

Назначение: Async SRT router worker: принимает SRT connection, проверяет route/active guard и проксирует payload в локальный TCP endpoint.

### line 413: `write_bytes`
Контекст: `free`.

Сигнатура: `async fn write_bytes(tcp: &mut TcpStream, bytes: Bytes) -> Result<(), String>`.

Параметры: `tcp: &mut TcpStream, bytes: Bytes`.

Назначение: Async IO helper для записи SRT payload в локальное TCP подключение с timeout/error mapping.

### line 419: `connect_local`
Контекст: `free`.

Сигнатура: `async fn connect_local(route: &Route, timeout: Duration) -> Result<TcpStream, String>`.

Параметры: `route: &Route, timeout: Duration`.

Назначение: Async IO helper для записи SRT payload в локальное TCP подключение с timeout/error mapping.

### line 437: `stream_name_from_request`
Контекст: `free`.

Сигнатура: `fn stream_name_from_request( request: &srt_tokio::ConnectionRequest, ) -> Result<String, &'static str>`.

Параметры: `request: &srt_tokio::ConnectionRequest,`.

Назначение: Stream-id parsing helper: извлекает и percent-decodes имя потока из SRT stream id / query-like payload.

### line 444: `stream_name_from_stream_id`
Контекст: `free`.

Сигнатура: `fn stream_name_from_stream_id(stream_id: &str) -> Option<String>`.

Параметры: `stream_id: &str`.

Назначение: Stream-id parsing helper: извлекает и percent-decodes имя потока из SRT stream id / query-like payload.

### line 451: `parse_stream_name_from_stream_id`
Контекст: `free`.

Сигнатура: `fn parse_stream_name_from_stream_id(stream_id: &str) -> Option<String>`.

Параметры: `stream_id: &str`.

Назначение: Stream-id parsing helper: извлекает и percent-decodes имя потока из SRT stream id / query-like payload.

### line 469: `percent_decode`
Контекст: `free`.

Сигнатура: `fn percent_decode(value: &str) -> Option<String>`.

Параметры: `value: &str`.

Назначение: Stream-id parsing helper: извлекает и percent-decodes имя потока из SRT stream id / query-like payload.

### line 494: `hex_value`
Контекст: `free`.

Сигнатура: `fn hex_value(value: u8) -> Option<u8>`.

Параметры: `value: u8`.

Назначение: Stream-id parsing helper: извлекает и percent-decodes имя потока из SRT stream id / query-like payload.

### line 503: `non_empty`
Контекст: `free`.

Сигнатура: `fn non_empty(value: &str) -> Option<String>`.

Параметры: `value: &str`.

Назначение: Stream-id parsing helper: извлекает и percent-decodes имя потока из SRT stream id / query-like payload.

### line 512: `route_for_stream`
Контекст: `free`.

Сигнатура: `fn route_for_stream( routes: &Arc<Mutex<HashMap<String, Route>>>, stream_name: &str, ) -> Option<Route>`.

Параметры: `routes: &Arc<Mutex<HashMap<String, Route>>>, stream_name: &str,`.

Назначение: Router state/event helper: ищет route, ведёт active set, форматирует bind address или посылает event в BEAM.

### line 519: `mark_stream_active`
Контекст: `free`.

Сигнатура: `fn mark_stream_active(active_streams: &Arc<Mutex<HashSet<String>>>, stream_name: &str) -> bool`.

Параметры: `active_streams: &Arc<Mutex<HashSet<String>>>, stream_name: &str`.

Назначение: Router state/event helper: ищет route, ведёт active set, форматирует bind address или посылает event в BEAM.

### line 527: `unmark_stream_active`
Контекст: `free`.

Сигнатура: `fn unmark_stream_active(active_streams: &Arc<Mutex<HashSet<String>>>, stream_name: &str)`.

Параметры: `active_streams: &Arc<Mutex<HashSet<String>>>, stream_name: &str`.

Назначение: Router state/event helper: ищет route, ведёт active set, форматирует bind address или посылает event в BEAM.

### line 533: `bind_addr`
Контекст: `free`.

Сигнатура: `fn bind_addr(host: &str, port: u16) -> Result<String, String>`.

Параметры: `host: &str, port: u16`.

Назначение: Router state/event helper: ищет route, ведёт active set, форматирует bind address или посылает event в BEAM.

### line 550: `send_event`
Контекст: `free`.

Сигнатура: `fn send_event( pid: &LocalPid, event: &str, stream_name: &str, peer: &str, bytes: u64, reason: &str, )`.

Параметры: `pid: &LocalPid, event: &str, stream_name: &str, peer: &str, bytes: u64, reason: &str,`.

Назначение: Router state/event helper: ищет route, ведёт active set, форматирует bind address или посылает event в BEAM.

### line 582: `tests::stream_name_from_sesame_stream_id`
Контекст: `tests`.

Сигнатура: `fn stream_name_from_sesame_stream_id()`.

Параметры: `нет`.

Назначение: Unit-тест parsing stream name из SRT stream id.
