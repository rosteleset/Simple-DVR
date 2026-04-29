#![allow(non_local_definitions)]

use ffmpeg::{codec, encoder, format, log, media, Dictionary, Rational};
use ffmpeg_next as ffmpeg;
use once_cell::sync::Lazy;
use rustler::{Atom, Env, Error, NifResult, ResourceArc, Term};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

mod atoms {
    rustler::atoms! {
        ok,
        error,
        running,
        stopped,
        failed
    }
}

#[derive(Clone)]
struct IngestConfig {
    source: String,
    playlist_path: String,
    segment_pattern: String,
    init_filename: String,
    segment_duration: f64,
    rtsp_transport_tcp: bool,
    copy_audio: bool,
}

struct SharedState {
    stop: AtomicBool,
    status: Mutex<IngestStatus>,
}

#[derive(Clone)]
enum IngestStatus {
    Running,
    Stopped,
    Failed(String),
}

struct IngestResource {
    shared: Arc<SharedState>,
    thread: Mutex<Option<thread::JoinHandle<()>>>,
}

static FFMPEG_INIT: Lazy<Result<(), String>> = Lazy::new(|| {
    ffmpeg::init().map_err(|e| format!("ffmpeg_init_failed:{e}"))?;
    ffmpeg::format::network::init();
    log::set_level(log::Level::Warning);
    Ok(())
});

fn load(env: Env, _term: Term) -> bool {
    let _ = rustler::resource!(IngestResource, env);
    true
}

#[rustler::nif]
fn nif_version() -> NifResult<String> {
    match &*FFMPEG_INIT {
        Ok(_) => Ok(ffmpeg::util::version().to_string()),
        Err(e) => Err(Error::Term(Box::new(e.clone()))),
    }
}

#[rustler::nif]
fn nif_start(
    source: String,
    playlist_path: String,
    segment_pattern: String,
    init_filename: String,
    segment_duration: f64,
    rtsp_transport_tcp: bool,
    copy_audio: bool,
) -> NifResult<(Atom, ResourceArc<IngestResource>)> {
    if let Err(e) = &*FFMPEG_INIT {
        return Err(Error::Term(Box::new(e.clone())));
    }

    let config = IngestConfig {
        source,
        playlist_path,
        segment_pattern,
        init_filename,
        segment_duration: if segment_duration.is_finite() && segment_duration > 0.0 {
            segment_duration
        } else {
            4.0
        },
        rtsp_transport_tcp,
        copy_audio,
    };

    let shared = Arc::new(SharedState {
        stop: AtomicBool::new(false),
        status: Mutex::new(IngestStatus::Running),
    });

    let thread_shared = Arc::clone(&shared);
    let handle = thread::spawn(move || {
        let result = run_ingest(config, Arc::clone(&thread_shared));

        let next_status = match result {
            Ok(()) => IngestStatus::Stopped,
            Err(reason) => {
                if thread_shared.stop.load(Ordering::Relaxed) {
                    IngestStatus::Stopped
                } else {
                    IngestStatus::Failed(reason)
                }
            }
        };

        if let Ok(mut status) = thread_shared.status.lock() {
            *status = next_status;
        }
    });

    let resource = ResourceArc::new(IngestResource {
        shared,
        thread: Mutex::new(Some(handle)),
    });

    Ok((atoms::ok(), resource))
}

#[rustler::nif]
fn nif_stop(resource: ResourceArc<IngestResource>) -> Atom {
    resource.shared.stop.store(true, Ordering::Relaxed);

    if let Ok(mut thread) = resource.thread.lock() {
        if let Some(handle) = thread.take() {
            let _ = wait_join(handle, Duration::from_millis(250));
        }
    }

    atoms::ok()
}

#[rustler::nif]
fn nif_alive(resource: ResourceArc<IngestResource>) -> bool {
    if resource.shared.stop.load(Ordering::Relaxed) {
        return false;
    }

    matches!(status(&resource), IngestStatus::Running)
}

#[rustler::nif]
fn nif_status(resource: ResourceArc<IngestResource>) -> (Atom, String) {
    match status(&resource) {
        IngestStatus::Running => (atoms::running(), String::new()),
        IngestStatus::Stopped => (atoms::stopped(), String::new()),
        IngestStatus::Failed(reason) => (atoms::failed(), reason),
    }
}

fn status(resource: &IngestResource) -> IngestStatus {
    resource
        .shared
        .status
        .lock()
        .map(|status| status.clone())
        .unwrap_or_else(|_| IngestStatus::Failed("status_lock_poisoned".to_string()))
}

fn wait_join(handle: thread::JoinHandle<()>, timeout: Duration) -> Option<thread::JoinHandle<()>> {
    let start = Instant::now();

    while start.elapsed() < timeout {
        if handle.is_finished() {
            let _ = handle.join();
            return None;
        }

        thread::sleep(Duration::from_millis(10));
    }

    Some(handle)
}

fn run_ingest(config: IngestConfig, shared: Arc<SharedState>) -> Result<(), String> {
    let mut input_options = Dictionary::new();

    if config.rtsp_transport_tcp {
        input_options.set("rtsp_transport", "tcp");
    }

    let mut ictx = format::input_with_dictionary(&config.source, input_options)
        .map_err(|e| format!("input_open_failed:{e}"))?;

    let mut octx = format::output_as(&config.playlist_path, "hls")
        .map_err(|e| format!("output_open_failed:{e}"))?;

    let mut stream_mapping = vec![-1; ictx.nb_streams() as usize];
    let mut ist_time_bases = vec![Rational(0, 1); ictx.nb_streams() as usize];
    let mut ost_index = 0i32;
    let mut video_selected = false;
    let mut audio_selected = false;

    for (ist_index, ist) in ictx.streams().enumerate() {
        let medium = ist.parameters().medium();
        let include = match medium {
            media::Type::Video if !video_selected => {
                video_selected = true;
                true
            }
            media::Type::Audio if config.copy_audio && !audio_selected => {
                audio_selected = true;
                true
            }
            _ => false,
        };

        if !include {
            continue;
        }

        stream_mapping[ist_index] = ost_index;
        ist_time_bases[ist_index] = ist.time_base();
        ost_index += 1;

        let mut ost = octx
            .add_stream(encoder::find(codec::Id::None))
            .map_err(|e| format!("output_stream_create_failed:{e}"))?;
        ost.set_parameters(ist.parameters());

        unsafe {
            (*ost.parameters().as_mut_ptr()).codec_tag = 0;
        }
    }

    if !video_selected {
        return Err("no_video_stream".to_string());
    }

    let mut output_options = Dictionary::new();
    output_options.set(
        "hls_time",
        &format_segment_duration(config.segment_duration),
    );
    output_options.set("hls_segment_type", "fmp4");
    output_options.set("hls_playlist_type", "event");
    output_options.set("hls_fmp4_init_filename", &config.init_filename);
    output_options.set("strftime", "1");
    output_options.set("strftime_mkdir", "1");
    output_options.set("hls_segment_filename", &config.segment_pattern);

    octx.write_header_with(output_options)
        .map_err(|e| format!("write_header_failed:{e}"))?;

    for (stream, mut packet) in ictx.packets() {
        if shared.stop.load(Ordering::Relaxed) {
            break;
        }

        let ist_index = stream.index();
        let mapped = stream_mapping.get(ist_index).copied().unwrap_or(-1);

        if mapped < 0 {
            continue;
        }

        let ost = octx
            .stream(mapped as usize)
            .ok_or_else(|| "output_stream_missing".to_string())?;

        packet.rescale_ts(ist_time_bases[ist_index], ost.time_base());
        packet.set_position(-1);
        packet.set_stream(mapped as usize);

        packet
            .write_interleaved(&mut octx)
            .map_err(|e| format!("write_packet_failed:{e}"))?;
    }

    octx.write_trailer()
        .map_err(|e| format!("write_trailer_failed:{e}"))?;

    Ok(())
}

fn format_segment_duration(duration: f64) -> String {
    if duration.fract() == 0.0 {
        format!("{}", duration as i64)
    } else {
        let mut value = format!("{duration:.3}");
        while value.contains('.') && value.ends_with('0') {
            value.pop();
        }
        if value.ends_with('.') {
            value.pop();
        }
        value
    }
}

rustler::init!("Elixir.SimpleMediaServer.Native.FFmpegIngest", load = load);
