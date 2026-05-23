use bytes::Bytes;
use futures::StreamExt;
use rustler::{Encoder, Env, LocalPid, OwnedEnv, ResourceArc, Term};
use srt_tokio::{
    access::RejectReason,
    options::{ByteCount, Receiver},
    SrtListener,
};
use std::collections::{HashMap, HashSet};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};
use tokio::io::AsyncWriteExt;
use tokio::net::TcpStream;
use tokio::runtime::Builder;
use tokio::time;

rustler::atoms! {
    sesame_dvr_srt_router_event
}

#[derive(Clone)]
struct Route {
    host: String,
    port: u16,
}

struct RouterStats {
    accepted: AtomicU64,
    rejected: AtomicU64,
    connected: AtomicU64,
    disconnected: AtomicU64,
    bytes: AtomicU64,
}

impl RouterStats {
    fn new() -> Self {
        Self {
            accepted: AtomicU64::new(0),
            rejected: AtomicU64::new(0),
            connected: AtomicU64::new(0),
            disconnected: AtomicU64::new(0),
            bytes: AtomicU64::new(0),
        }
    }
}

pub struct SrtRouterResource {
    stop: Arc<AtomicBool>,
    routes: Arc<Mutex<HashMap<String, Route>>>,
    active_streams: Arc<Mutex<HashSet<String>>>,
    stats: Arc<RouterStats>,
    thread: Mutex<Option<thread::JoinHandle<()>>>,
}

impl Drop for SrtRouterResource {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Relaxed);
    }
}

#[derive(Clone)]
pub struct SrtRouterConfig {
    pub bind_host: String,
    pub port: u16,
    pub latency_ms: u64,
    pub passphrase: Option<String>,
    pub pbkeylen: u16,
    pub local_connect_timeout_ms: u64,
    pub event_pid: LocalPid,
}

#[derive(Clone)]
struct RouterContext {
    routes: Arc<Mutex<HashMap<String, Route>>>,
    active_streams: Arc<Mutex<HashSet<String>>>,
    stop: Arc<AtomicBool>,
    stats: Arc<RouterStats>,
    event_pid: LocalPid,
    local_connect_timeout: Duration,
}

pub fn register_resource(env: Env) {
    let _ = rustler::resource!(SrtRouterResource, env);
}

pub fn start(config: SrtRouterConfig) -> Result<ResourceArc<SrtRouterResource>, String> {
    let bind_addr = bind_addr(&config.bind_host, config.port)?;
    let stop = Arc::new(AtomicBool::new(false));
    let routes = Arc::new(Mutex::new(HashMap::new()));
    let active_streams = Arc::new(Mutex::new(HashSet::new()));
    let stats = Arc::new(RouterStats::new());

    let context = RouterContext {
        routes: Arc::clone(&routes),
        active_streams: Arc::clone(&active_streams),
        stop: Arc::clone(&stop),
        stats: Arc::clone(&stats),
        event_pid: config.event_pid,
        local_connect_timeout: Duration::from_millis(config.local_connect_timeout_ms.max(1_000)),
    };

    let thread = thread::Builder::new()
        .name("sesame-srt-router".to_string())
        .stack_size(1024 * 1024)
        .spawn(move || {
            let runtime = match Builder::new_multi_thread()
                .worker_threads(2)
                .thread_name("sesame-srt-router-rt")
                .enable_all()
                .build()
            {
                Ok(runtime) => runtime,
                Err(error) => {
                    send_event(
                        &context.event_pid,
                        "failed",
                        "",
                        "",
                        0,
                        &format!("runtime_create_failed:{error}"),
                    );
                    return;
                }
            };

            runtime.block_on(run_router(bind_addr, config, context));
        })
        .map_err(|error| format!("srt_router_thread_spawn_failed:{error}"))?;

    Ok(ResourceArc::new(SrtRouterResource {
        stop,
        routes,
        active_streams,
        stats,
        thread: Mutex::new(Some(thread)),
    }))
}

pub fn set_routes(
    resource: &ResourceArc<SrtRouterResource>,
    routes: Vec<(String, String, u16)>,
) -> Result<(), String> {
    let mut next = HashMap::new();

    for (stream_name, host, port) in routes {
        let stream_name = stream_name.trim();
        let host = host.trim();

        if stream_name.is_empty() || host.is_empty() || port == 0 {
            continue;
        }

        next.insert(
            stream_name.to_string(),
            Route {
                host: host.to_string(),
                port,
            },
        );
    }

    let mut current = resource
        .routes
        .lock()
        .map_err(|_| "srt_router_routes_lock_poisoned".to_string())?;
    *current = next;
    Ok(())
}

pub fn stop(resource: &ResourceArc<SrtRouterResource>, timeout_ms: u64) -> Result<(), String> {
    resource.stop.store(true, Ordering::Relaxed);

    let mut thread = resource
        .thread
        .lock()
        .map_err(|_| "srt_router_thread_lock_poisoned".to_string())?;

    let Some(handle) = thread.take() else {
        return Ok(());
    };

    let timeout = Duration::from_millis(timeout_ms.max(1));
    let start = Instant::now();

    while start.elapsed() < timeout {
        if handle.is_finished() {
            let _ = handle.join();
            return Ok(());
        }

        thread::sleep(Duration::from_millis(10));
    }

    *thread = Some(handle);
    Err("srt_router_thread_still_running".to_string())
}

pub fn stats<'a>(
    env: Env<'a>,
    resource: &ResourceArc<SrtRouterResource>,
) -> rustler::NifResult<Term<'a>> {
    let route_count = resource
        .routes
        .lock()
        .map(|routes| routes.len())
        .unwrap_or(0);
    let active_count = resource
        .active_streams
        .lock()
        .map(|active| active.len())
        .unwrap_or(0);

    Term::map_new(env)
        .map_put("routes", route_count)?
        .map_put("active", active_count)?
        .map_put("accepted", resource.stats.accepted.load(Ordering::Relaxed))?
        .map_put("rejected", resource.stats.rejected.load(Ordering::Relaxed))?
        .map_put(
            "connected",
            resource.stats.connected.load(Ordering::Relaxed),
        )?
        .map_put(
            "disconnected",
            resource.stats.disconnected.load(Ordering::Relaxed),
        )?
        .map_put("bytes", resource.stats.bytes.load(Ordering::Relaxed))
}

async fn run_router(bind_addr: String, config: SrtRouterConfig, context: RouterContext) {
    let latency = Duration::from_millis(config.latency_ms.max(20));
    let mut builder = SrtListener::builder()
        .with(Receiver {
            latency,
            buffer_size: ByteCount(8192 * 512),
            ..Default::default()
        })
        .latency(latency);

    if let Some(passphrase) = config
        .passphrase
        .as_deref()
        .filter(|value| !value.is_empty())
    {
        builder = builder.encryption(config.pbkeylen, passphrase.to_string());
    }

    let (_binding, mut incoming) = match builder.bind(bind_addr.clone()).await {
        Ok(value) => value,
        Err(error) => {
            send_event(
                &context.event_pid,
                "failed",
                "",
                "",
                0,
                &format!("bind_failed:{error}"),
            );
            return;
        }
    };

    send_event(&context.event_pid, "listening", "", &bind_addr, 0, "");

    loop {
        if context.stop.load(Ordering::Relaxed) {
            break;
        }

        tokio::select! {
            maybe_request = incoming.incoming().next() => {
                let Some(request) = maybe_request else {
                    break;
                };

                let request_context = context.clone();
                tokio::spawn(async move {
                    handle_connection_request(request, request_context).await;
                });
            }
            _ = time::sleep(Duration::from_millis(250)) => {}
        }
    }

    send_event(&context.event_pid, "stopped", "", "", 0, "");
}

async fn handle_connection_request(request: srt_tokio::ConnectionRequest, context: RouterContext) {
    let peer = request.remote().to_string();
    let stream_name = match stream_name_from_request(&request) {
        Ok(stream_name) => stream_name,
        Err(reason) => {
            context.stats.rejected.fetch_add(1, Ordering::Relaxed);
            send_event(&context.event_pid, "rejected", "", &peer, 0, reason);
            let _ = request.reject(RejectReason::User(400)).await;
            return;
        }
    };

    let Some(route) = route_for_stream(&context.routes, &stream_name) else {
        context.stats.rejected.fetch_add(1, Ordering::Relaxed);
        send_event(
            &context.event_pid,
            "rejected",
            &stream_name,
            &peer,
            0,
            "unknown_stream",
        );
        let _ = request.reject(RejectReason::User(404)).await;
        return;
    };

    if !mark_stream_active(&context.active_streams, &stream_name) {
        context.stats.rejected.fetch_add(1, Ordering::Relaxed);
        send_event(
            &context.event_pid,
            "rejected",
            &stream_name,
            &peer,
            0,
            "stream_already_active",
        );
        let _ = request.reject(RejectReason::User(409)).await;
        return;
    }

    context.stats.accepted.fetch_add(1, Ordering::Relaxed);

    let result = handle_accepted_connection(request, route, &stream_name, &peer, &context).await;

    unmark_stream_active(&context.active_streams, &stream_name);

    if let Err(reason) = result {
        send_event(&context.event_pid, "error", &stream_name, &peer, 0, &reason);
        context.stats.disconnected.fetch_add(1, Ordering::Relaxed);
        send_event(
            &context.event_pid,
            "disconnected",
            &stream_name,
            &peer,
            0,
            "",
        );
    }
}

async fn handle_accepted_connection(
    request: srt_tokio::ConnectionRequest,
    route: Route,
    stream_name: &str,
    peer: &str,
    context: &RouterContext,
) -> Result<(), String> {
    let mut srt_socket = request
        .accept(None)
        .await
        .map_err(|error| format!("accept_failed:{error}"))?;

    let mut tcp = connect_local(&route, context.local_connect_timeout)
        .await
        .map_err(|error| format!("local_connect_failed:{error}"))?;

    context.stats.connected.fetch_add(1, Ordering::Relaxed);
    send_event(&context.event_pid, "connected", stream_name, peer, 0, "");

    let mut bytes_total = 0_u64;
    let mut last_heartbeat = Instant::now();

    loop {
        if context.stop.load(Ordering::Relaxed) {
            break;
        }

        let Some(next) = srt_socket.next().await else {
            break;
        };
        let (_when, bytes) = next.map_err(|error| format!("srt_read_failed:{error}"))?;

        let byte_count = bytes.len() as u64;
        write_bytes(&mut tcp, bytes).await?;

        bytes_total = bytes_total.saturating_add(byte_count);
        context.stats.bytes.fetch_add(byte_count, Ordering::Relaxed);

        if last_heartbeat.elapsed() >= Duration::from_secs(2) {
            send_event(
                &context.event_pid,
                "heartbeat",
                stream_name,
                peer,
                bytes_total,
                "",
            );
            last_heartbeat = Instant::now();
        }
    }

    context.stats.disconnected.fetch_add(1, Ordering::Relaxed);
    send_event(
        &context.event_pid,
        "disconnected",
        stream_name,
        peer,
        bytes_total,
        "",
    );

    Ok(())
}

async fn write_bytes(tcp: &mut TcpStream, bytes: Bytes) -> Result<(), String> {
    tcp.write_all(&bytes)
        .await
        .map_err(|error| format!("local_write_failed:{error}"))
}

async fn connect_local(route: &Route, timeout: Duration) -> Result<TcpStream, String> {
    let target = format!("{}:{}", route.host, route.port);
    let start = Instant::now();
    let mut last_error = None;

    while start.elapsed() < timeout {
        match TcpStream::connect(&target).await {
            Ok(stream) => return Ok(stream),
            Err(error) => {
                last_error = Some(error.to_string());
                time::sleep(Duration::from_millis(100)).await;
            }
        }
    }

    Err(last_error.unwrap_or_else(|| "timeout".to_string()))
}

fn stream_name_from_request(
    request: &srt_tokio::ConnectionRequest,
) -> Result<String, &'static str> {
    let stream_id = request.stream_id().ok_or("missing_streamid")?.as_str();
    stream_name_from_stream_id(stream_id).ok_or("invalid_streamid")
}

fn stream_name_from_stream_id(stream_id: &str) -> Option<String> {
    parse_stream_name_from_stream_id(stream_id).or_else(|| {
        let decoded = percent_decode(stream_id)?;
        parse_stream_name_from_stream_id(&decoded)
    })
}

fn parse_stream_name_from_stream_id(stream_id: &str) -> Option<String> {
    let trimmed = stream_id.trim();

    let payload = trimmed
        .strip_prefix("sesame:")
        .or_else(|| trimmed.strip_prefix("#!::"))
        .unwrap_or(trimmed);

    payload.split(',').find_map(|part| {
        let (key, value) = part.split_once('=')?;
        if key.trim() == "stream" {
            non_empty(value)
        } else {
            None
        }
    })
}

fn percent_decode(value: &str) -> Option<String> {
    let bytes = value.as_bytes();
    if !bytes.contains(&b'%') {
        return None;
    }

    let mut decoded = Vec::with_capacity(bytes.len());
    let mut index = 0;
    while index < bytes.len() {
        if bytes[index] == b'%' && index + 2 < bytes.len() {
            if let (Some(high), Some(low)) =
                (hex_value(bytes[index + 1]), hex_value(bytes[index + 2]))
            {
                decoded.push((high << 4) | low);
                index += 3;
                continue;
            }
        }
        decoded.push(bytes[index]);
        index += 1;
    }

    String::from_utf8(decoded).ok()
}

fn hex_value(value: u8) -> Option<u8> {
    match value {
        b'0'..=b'9' => Some(value - b'0'),
        b'a'..=b'f' => Some(value - b'a' + 10),
        b'A'..=b'F' => Some(value - b'A' + 10),
        _ => None,
    }
}

fn non_empty(value: &str) -> Option<String> {
    let trimmed = value.trim();
    if trimmed.is_empty() {
        None
    } else {
        Some(trimmed.to_string())
    }
}

fn route_for_stream(
    routes: &Arc<Mutex<HashMap<String, Route>>>,
    stream_name: &str,
) -> Option<Route> {
    routes.lock().ok()?.get(stream_name).cloned()
}

fn mark_stream_active(active_streams: &Arc<Mutex<HashSet<String>>>, stream_name: &str) -> bool {
    let Ok(mut active) = active_streams.lock() else {
        return false;
    };

    active.insert(stream_name.to_string())
}

fn unmark_stream_active(active_streams: &Arc<Mutex<HashSet<String>>>, stream_name: &str) {
    if let Ok(mut active) = active_streams.lock() {
        active.remove(stream_name);
    }
}

fn bind_addr(host: &str, port: u16) -> Result<String, String> {
    let host = host.trim();
    if host.is_empty() {
        return Err("srt_router_bind_host_empty".to_string());
    }

    if port == 0 {
        return Err("srt_router_port_empty".to_string());
    }

    if host.contains(':') && !host.starts_with('[') {
        Ok(format!("[{host}]:{port}"))
    } else {
        Ok(format!("{host}:{port}"))
    }
}

fn send_event(
    pid: &LocalPid,
    event: &str,
    stream_name: &str,
    peer: &str,
    bytes: u64,
    reason: &str,
) {
    let mut env = OwnedEnv::new();
    let event = event.to_string();
    let stream_name = stream_name.to_string();
    let peer = peer.to_string();
    let reason = reason.to_string();

    let _ = env.send_and_clear(pid, |env| {
        (
            sesame_dvr_srt_router_event(),
            event,
            stream_name,
            peer,
            bytes,
            reason,
        )
            .encode(env)
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stream_name_from_sesame_stream_id() {
        assert_eq!(
            stream_name_from_stream_id("sesame:stream=cam-a"),
            Some("cam-a".to_string())
        );
        assert_eq!(
            stream_name_from_stream_id("sesame:stream=cam-a,token=secret"),
            Some("cam-a".to_string())
        );
        assert_eq!(
            stream_name_from_stream_id("#!::stream=cam-a"),
            Some("cam-a".to_string())
        );
        assert_eq!(
            stream_name_from_stream_id("sesame%3Astream%3Dcam-a"),
            Some("cam-a".to_string())
        );
        assert_eq!(
            stream_name_from_stream_id("%23%21%3A%3Astream%3Dcam-a"),
            Some("cam-a".to_string())
        );
        assert_eq!(stream_name_from_stream_id("invalid"), None);
    }
}
