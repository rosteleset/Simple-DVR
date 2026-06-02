use crate::license_guard;
use rustler::{Encoder, Env, NifResult, Term};

mod atoms {
    rustler::atoms! {
        ok,
        error,
        segment_uri,
        init_uri,
        init_byterange,
        segment_byterange,
        init_discontinuity_key,
        discontinuity,
        duration,
        program_date_time,
        length,
        offset
    }
}

#[derive(Clone, Debug, PartialEq)]
struct PlaylistEntry {
    segment_uri: String,
    init_map: Option<InitMap>,
    segment_byterange: Option<String>,
    discontinuity_key: Option<String>,
    discontinuity: bool,
    duration: Option<f64>,
    program_date_time: Option<String>,
}

#[derive(Clone, Debug, PartialEq)]
struct InitMap {
    uri: String,
    byterange: Option<String>,
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nif_hls_playlist_build_entries<'a>(
    env: Env<'a>,
    entries: Vec<Term<'a>>,
    mode: String,
    segment_duration: f64,
    media_sequence: i64,
) -> NifResult<Term<'a>> {
    if let Err(error) = license_guard::require_hls_playlist_if_loaded() {
        return Ok((atoms::error(), license_guard::error_term(env, error)).encode(env));
    }

    match build_playlist_from_terms(entries, &mode, segment_duration, media_sequence) {
        Ok(playlist) => Ok((atoms::ok(), playlist).encode(env)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

fn build_playlist_from_terms(
    entries: Vec<Term>,
    mode: &str,
    segment_duration: f64,
    media_sequence: i64,
) -> Result<String, String> {
    let entries = entries
        .into_iter()
        .map(entry_from_term)
        .collect::<Result<Vec<_>, _>>()?;

    Ok(build_playlist(
        &entries,
        mode,
        segment_duration,
        media_sequence,
    ))
}

fn build_playlist(
    entries: &[PlaylistEntry],
    mode: &str,
    segment_duration: f64,
    media_sequence: i64,
) -> String {
    let mut playlist = String::new();
    playlist.push_str("#EXTM3U\n");
    playlist.push_str("#EXT-X-VERSION:7\n");
    playlist.push_str("#EXT-X-TARGETDURATION:");
    playlist.push_str(&target_duration(entries, segment_duration).to_string());
    playlist.push('\n');

    if mode == "live" {
        playlist.push_str("#EXT-X-MEDIA-SEQUENCE:");
        playlist.push_str(&media_sequence.to_string());
        playlist.push('\n');
        if media_sequence > 0 && continuous_live_discontinuities(entries) {
            playlist.push_str("#EXT-X-DISCONTINUITY-SEQUENCE:");
            playlist.push_str(&media_sequence.to_string());
            playlist.push('\n');
        }
    } else if mode == "event" {
        playlist.push_str("#EXT-X-PLAYLIST-TYPE:EVENT\n");
        playlist.push_str("#EXT-X-MEDIA-SEQUENCE:");
        playlist.push_str(&media_sequence.to_string());
        playlist.push('\n');
    } else {
        playlist.push_str("#EXT-X-PLAYLIST-TYPE:VOD\n");
    }

    append_entry_lines(&mut playlist, entries, segment_duration);

    if mode != "live" && mode != "event" {
        playlist.push_str("#EXT-X-ENDLIST");
    }

    playlist
}

fn append_entry_lines(playlist: &mut String, entries: &[PlaylistEntry], segment_duration: f64) {
    let force_full_file_self_initializing = full_file_self_initializing_playlist(entries);
    let mut previous_map: Option<InitMap> = None;
    let mut previous_discontinuity_key: Option<String> = None;
    let mut first = true;

    for entry in entries {
        let discontinuity_line = !first
            && (entry.discontinuity || previous_discontinuity_key != entry.discontinuity_key);
        if discontinuity_line {
            playlist.push_str("#EXT-X-DISCONTINUITY\n");
        }

        let full_file_self_initializing = (force_full_file_self_initializing || discontinuity_line)
            && is_self_initializing_key(entry.discontinuity_key.as_deref());
        let use_previous_map = !full_file_self_initializing
            && is_self_initializing_key(entry.discontinuity_key.as_deref())
            && !entry.discontinuity
            && previous_discontinuity_key == entry.discontinuity_key
            && previous_map.is_some()
            && entry.init_map.is_some();
        let current_map = if full_file_self_initializing {
            // EXT-X-MAP is sticky until another map appears. Once a
            // self-initializing segment after EXT-X-DISCONTINUITY must be
            // served whole for VLC, the whole self-initializing window must
            // avoid EXT-X-MAP/BYTERANGE so players do not prepend an old init
            // map and then read a second moov from the full segment.
            None
        } else if use_previous_map {
            previous_map.as_ref()
        } else {
            entry.init_map.as_ref()
        };

        match (&previous_map, current_map) {
            (None, None) if first => {}
            (None, Some(map)) if first => append_map_line(playlist, map),
            (Some(previous), Some(map)) if previous == map => {}
            (_, Some(map)) => append_map_line(playlist, map),
            (_, None) => {}
        }

        if let Some(program_date_time) = &entry.program_date_time {
            playlist.push_str("#EXT-X-PROGRAM-DATE-TIME:");
            playlist.push_str(program_date_time);
            playlist.push('\n');
        }

        playlist.push_str("#EXTINF:");
        playlist.push_str(&format!("{:.3}", entry_duration(entry, segment_duration)));
        playlist.push_str(",\n");

        if !full_file_self_initializing {
            if let Some(byterange) = &entry.segment_byterange {
                playlist.push_str("#EXT-X-BYTERANGE:");
                playlist.push_str(byterange);
                playlist.push('\n');
            }
        }

        playlist.push_str(&entry.segment_uri);
        playlist.push('\n');

        if full_file_self_initializing {
            previous_map = None;
        } else if !use_previous_map {
            previous_map = entry.init_map.clone();
        }
        previous_discontinuity_key = entry.discontinuity_key.clone();
        first = false;
    }
}

fn full_file_self_initializing_playlist(entries: &[PlaylistEntry]) -> bool {
    let mut previous_discontinuity_key: Option<String> = None;
    let mut first = true;

    for entry in entries {
        let discontinuity_line = !first
            && (entry.discontinuity || previous_discontinuity_key != entry.discontinuity_key);

        if discontinuity_line && is_self_initializing_key(entry.discontinuity_key.as_deref()) {
            return true;
        }

        previous_discontinuity_key = entry.discontinuity_key.clone();
        first = false;
    }

    false
}

fn is_self_initializing_key(key: Option<&str>) -> bool {
    key.map(|value| {
        value == "entry:self_initializing_fmp4"
            || value.starts_with("entry:self_initializing_fmp4:")
            || value == "self_initializing_fmp4"
            || value.starts_with("self_initializing_fmp4:")
    })
    .unwrap_or(false)
}

fn append_map_line(playlist: &mut String, map: &InitMap) {
    playlist.push_str("#EXT-X-MAP:URI=\"");
    playlist.push_str(&map.uri);
    playlist.push('"');

    if let Some(byterange) = &map.byterange {
        playlist.push_str(",BYTERANGE=\"");
        playlist.push_str(byterange);
        playlist.push('"');
    }

    playlist.push('\n');
}

fn continuous_live_discontinuities(entries: &[PlaylistEntry]) -> bool {
    entries.len() > 1 && entries.iter().skip(1).all(|entry| entry.discontinuity)
}

fn target_duration(entries: &[PlaylistEntry], fallback_duration: f64) -> i64 {
    let target = if entries.is_empty() {
        fallback_duration_value(fallback_duration)
    } else {
        entries
            .iter()
            .map(|entry| entry_duration(entry, fallback_duration))
            .fold(0.0, f64::max)
    };

    target.ceil().max(1.0) as i64
}

fn entry_duration(entry: &PlaylistEntry, fallback_duration: f64) -> f64 {
    entry
        .duration
        .filter(|duration| *duration > 0.0 && duration.is_finite())
        .unwrap_or_else(|| fallback_duration_value(fallback_duration))
}

fn fallback_duration_value(value: f64) -> f64 {
    if value > 0.0 && value.is_finite() {
        value
    } else {
        1.0
    }
}

fn entry_from_term(term: Term) -> Result<PlaylistEntry, String> {
    let segment_uri = term
        .map_get(atoms::segment_uri())
        .map_err(|_| "hls_playlist_entry_missing_segment_uri".to_string())?
        .decode::<String>()
        .map_err(|_| "hls_playlist_entry_invalid_segment_uri".to_string())?;

    let init_map = init_map_from_term(term);
    let discontinuity_key = discontinuity_key_from_term(term, init_map.as_ref());

    Ok(PlaylistEntry {
        segment_uri,
        init_map,
        segment_byterange: optional_byterange_value(term.map_get(atoms::segment_byterange()).ok()),
        discontinuity_key,
        discontinuity: optional_bool(term.map_get(atoms::discontinuity()).ok()),
        duration: optional_number(term.map_get(atoms::duration()).ok()),
        program_date_time: optional_string_value(term.map_get(atoms::program_date_time()).ok()),
    })
}

fn init_map_from_term(term: Term) -> Option<InitMap> {
    let uri = term
        .map_get(atoms::init_uri())
        .ok()?
        .decode::<String>()
        .ok()?;

    Some(InitMap {
        uri,
        byterange: optional_byterange_value(term.map_get(atoms::init_byterange()).ok()),
    })
}

fn discontinuity_key_from_term(term: Term, init_map: Option<&InitMap>) -> Option<String> {
    if let Ok(key_term) = term.map_get(atoms::init_discontinuity_key()) {
        if let Ok(key) = key_term.atom_to_string() {
            return Some(format!("entry:{}", key));
        }

        if let Ok(key) = key_term.decode::<String>() {
            return Some(format!("entry:{}", key));
        }

        return Some("entry:init_discontinuity_key".to_string());
    }

    init_map.map(map_key)
}

fn map_key(map: &InitMap) -> String {
    match &map.byterange {
        Some(byterange) => format!("map:{}:{}", map.uri, byterange),
        None => format!("map:{}:", map.uri),
    }
}

fn optional_bool(term: Option<Term>) -> bool {
    term.and_then(|term| term.decode::<bool>().ok())
        .unwrap_or(false)
}

fn optional_number(term: Option<Term>) -> Option<f64> {
    term.and_then(|term| {
        term.decode::<f64>()
            .ok()
            .or_else(|| term.decode::<i64>().ok().map(|value| value as f64))
    })
    .filter(|value| *value > 0.0 && value.is_finite())
}

fn optional_string_value(term: Option<Term>) -> Option<String> {
    term.and_then(|term| term.decode::<String>().ok())
        .filter(|value| !value.is_empty())
}

fn optional_byterange_value(term: Option<Term>) -> Option<String> {
    let term = term?;

    if let Ok((length, offset)) = term.decode::<(i64, i64)>() {
        return Some(format!("{}@{}", length, offset));
    }

    if let Ok(length) = term.decode::<i64>() {
        return Some(length.to_string());
    }

    let length = term.map_get(atoms::length()).ok()?.decode::<i64>().ok()?;
    let offset = term
        .map_get(atoms::offset())
        .ok()
        .and_then(|offset| offset.decode::<i64>().ok());

    match offset {
        Some(offset) => Some(format!("{}@{}", length, offset)),
        None => Some(length.to_string()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn builds_vod_playlist_with_map_discontinuity_and_endlist() {
        let playlist = build_playlist(
            &[
                PlaylistEntry {
                    segment_uri: "/dvr/cam1/a.fmp4".to_string(),
                    init_map: Some(InitMap {
                        uri: "/dvr/cam1/init-old.mp4".to_string(),
                        byterange: None,
                    }),
                    segment_byterange: None,
                    discontinuity_key: Some("map:/dvr/cam1/init-old.mp4:".to_string()),
                    discontinuity: false,
                    duration: Some(4.0),
                    program_date_time: None,
                },
                PlaylistEntry {
                    segment_uri: "/dvr/cam1/b.fmp4".to_string(),
                    init_map: Some(InitMap {
                        uri: "/dvr/cam1/init.mp4".to_string(),
                        byterange: None,
                    }),
                    segment_byterange: None,
                    discontinuity_key: Some("map:/dvr/cam1/init.mp4:".to_string()),
                    discontinuity: false,
                    duration: Some(10.4),
                    program_date_time: None,
                },
            ],
            "vod",
            4.0,
            0,
        );

        assert!(playlist.contains("#EXT-X-TARGETDURATION:11\n"));
        assert!(playlist.contains("#EXT-X-MAP:URI=\"/dvr/cam1/init-old.mp4\"\n#EXTINF:4.000,"));
        assert!(playlist.contains(
            "/dvr/cam1/a.fmp4\n#EXT-X-DISCONTINUITY\n#EXT-X-MAP:URI=\"/dvr/cam1/init.mp4\""
        ));
        assert!(playlist.ends_with("#EXT-X-ENDLIST"));
    }

    #[test]
    fn emits_program_date_time_before_segment_duration() {
        let playlist = build_playlist(
            &[PlaylistEntry {
                segment_uri: "/dvr/cam1/1000.fmp4".to_string(),
                init_map: None,
                segment_byterange: None,
                discontinuity_key: None,
                discontinuity: false,
                duration: Some(4.0),
                program_date_time: Some("2026-06-01T02:23:00.000Z".to_string()),
            }],
            "vod",
            4.0,
            0,
        );

        assert!(
            playlist.contains("#EXT-X-PROGRAM-DATE-TIME:2026-06-01T02:23:00.000Z\n#EXTINF:4.000,")
        );
    }

    #[test]
    fn builds_live_playlist_with_byteranges() {
        let playlist = build_playlist(
            &[PlaylistEntry {
                segment_uri: "/dvr/cam1/1000.fmp4".to_string(),
                init_map: Some(InitMap {
                    uri: "/dvr/cam1/1000.fmp4".to_string(),
                    byterange: Some("1200@0".to_string()),
                }),
                segment_byterange: Some("8100@1200".to_string()),
                discontinuity_key: Some("entry:init_discontinuity_key".to_string()),
                discontinuity: false,
                duration: Some(4.0),
                program_date_time: None,
            }],
            "live",
            4.0,
            7,
        );

        assert!(playlist.contains("#EXT-X-MEDIA-SEQUENCE:7\n"));
        assert!(playlist.contains("#EXT-X-MAP:URI=\"/dvr/cam1/1000.fmp4\",BYTERANGE=\"1200@0\"\n"));
        assert!(playlist.contains("#EXT-X-BYTERANGE:8100@1200\n"));
        assert!(!playlist.contains("#EXT-X-ENDLIST"));
    }

    #[test]
    fn builds_event_playlist_without_endlist() {
        let playlist = build_playlist(
            &[PlaylistEntry {
                segment_uri: "/dvr/cam1/1000.fmp4".to_string(),
                init_map: Some(InitMap {
                    uri: "/dvr/cam1/init.mp4".to_string(),
                    byterange: None,
                }),
                segment_byterange: None,
                discontinuity_key: Some("map:/dvr/cam1/init.mp4:".to_string()),
                discontinuity: false,
                duration: Some(4.0),
                program_date_time: None,
            }],
            "event",
            4.0,
            7,
        );

        assert!(playlist.contains("#EXT-X-PLAYLIST-TYPE:EVENT\n"));
        assert!(playlist.contains("#EXT-X-MEDIA-SEQUENCE:7\n"));
        assert!(!playlist.contains("#EXT-X-ENDLIST"));
    }

    #[test]
    fn builds_live_playlist_with_discontinuity_sequence_for_sliding_discontinuities() {
        let playlist = build_playlist(
            &[
                PlaylistEntry {
                    segment_uri: "/dvr/cam1/1000.fmp4".to_string(),
                    init_map: Some(InitMap {
                        uri: "/dvr/cam1/1000.fmp4".to_string(),
                        byterange: Some("1200@0".to_string()),
                    }),
                    segment_byterange: Some("8100@1200".to_string()),
                    discontinuity_key: Some("entry:self_initializing_fmp4".to_string()),
                    discontinuity: false,
                    duration: Some(4.0),
                    program_date_time: None,
                },
                PlaylistEntry {
                    segment_uri: "/dvr/cam1/1004.fmp4".to_string(),
                    init_map: Some(InitMap {
                        uri: "/dvr/cam1/1004.fmp4".to_string(),
                        byterange: Some("1190@0".to_string()),
                    }),
                    segment_byterange: Some("7900@1190".to_string()),
                    discontinuity_key: Some("entry:self_initializing_fmp4".to_string()),
                    discontinuity: true,
                    duration: Some(4.0),
                    program_date_time: None,
                },
            ],
            "live",
            4.0,
            42,
        );

        assert!(playlist.contains("#EXT-X-MEDIA-SEQUENCE:42\n#EXT-X-DISCONTINUITY-SEQUENCE:42\n"));
        assert_eq!(playlist.matches("#EXT-X-MAP:").count(), 0);
        assert_eq!(playlist.matches("#EXT-X-BYTERANGE:").count(), 0);
        assert!(playlist.contains("#EXTINF:4.000,\n/dvr/cam1/1000.fmp4"));
        assert!(playlist.contains("#EXT-X-DISCONTINUITY\n#EXTINF:4.000,\n/dvr/cam1/1004.fmp4"));
    }

    #[test]
    fn reuses_map_for_compatible_self_initializing_fmp4_segments() {
        let playlist = build_playlist(
            &[
                PlaylistEntry {
                    segment_uri: "/dvr/cam1/1000.fmp4".to_string(),
                    init_map: Some(InitMap {
                        uri: "/dvr/cam1/1000.fmp4".to_string(),
                        byterange: Some("1200@0".to_string()),
                    }),
                    segment_byterange: Some("8100@1200".to_string()),
                    discontinuity_key: Some("entry:self_initializing_fmp4:abc".to_string()),
                    discontinuity: false,
                    duration: Some(4.0),
                    program_date_time: None,
                },
                PlaylistEntry {
                    segment_uri: "/dvr/cam1/1004.fmp4".to_string(),
                    init_map: Some(InitMap {
                        uri: "/dvr/cam1/1004.fmp4".to_string(),
                        byterange: Some("1190@0".to_string()),
                    }),
                    segment_byterange: Some("7900@1190".to_string()),
                    discontinuity_key: Some("entry:self_initializing_fmp4:abc".to_string()),
                    discontinuity: false,
                    duration: Some(4.0),
                    program_date_time: None,
                },
            ],
            "live",
            4.0,
            42,
        );

        assert!(playlist.contains("#EXT-X-MAP:URI=\"/dvr/cam1/1000.fmp4\",BYTERANGE=\"1200@0\""));
        assert!(!playlist.contains("#EXT-X-MAP:URI=\"/dvr/cam1/1004.fmp4\",BYTERANGE=\"1190@0\""));
        assert!(playlist.contains("#EXT-X-BYTERANGE:8100@1200"));
        assert!(playlist.contains("#EXT-X-BYTERANGE:7900@1190"));
    }

    #[test]
    fn serves_full_self_initializing_fmp4_when_signature_changes() {
        let playlist = build_playlist(
            &[
                PlaylistEntry {
                    segment_uri: "/dvr/cam1/1000.fmp4".to_string(),
                    init_map: Some(InitMap {
                        uri: "/dvr/cam1/1000.fmp4".to_string(),
                        byterange: Some("1200@0".to_string()),
                    }),
                    segment_byterange: Some("8100@1200".to_string()),
                    discontinuity_key: Some("entry:self_initializing_fmp4:abc".to_string()),
                    discontinuity: false,
                    duration: Some(4.0),
                    program_date_time: None,
                },
                PlaylistEntry {
                    segment_uri: "/dvr/cam1/1004.fmp4".to_string(),
                    init_map: Some(InitMap {
                        uri: "/dvr/cam1/1004.fmp4".to_string(),
                        byterange: Some("1190@0".to_string()),
                    }),
                    segment_byterange: Some("7900@1190".to_string()),
                    discontinuity_key: Some("entry:self_initializing_fmp4:def".to_string()),
                    discontinuity: false,
                    duration: Some(4.0),
                    program_date_time: None,
                },
            ],
            "live",
            4.0,
            42,
        );

        assert!(!playlist.contains("#EXT-X-MAP:URI=\"/dvr/cam1/1000.fmp4\",BYTERANGE=\"1200@0\""));
        assert!(!playlist.contains("#EXT-X-MAP:URI=\"/dvr/cam1/1004.fmp4\",BYTERANGE=\"1190@0\""));
        assert!(!playlist.contains("#EXT-X-BYTERANGE:8100@1200"));
        assert!(!playlist.contains("#EXT-X-BYTERANGE:7900@1190"));
        assert!(playlist.contains("#EXT-X-DISCONTINUITY"));
        assert!(playlist.contains("#EXTINF:4.000,\n/dvr/cam1/1000.fmp4"));
        assert!(playlist.contains("#EXT-X-DISCONTINUITY\n#EXTINF:4.000,\n/dvr/cam1/1004.fmp4"));
    }

    #[test]
    fn target_duration_does_not_include_fallback_when_entries_have_durations() {
        let playlist = build_playlist(
            &[PlaylistEntry {
                segment_uri: "/dvr/cam1/short.fmp4".to_string(),
                init_map: None,
                segment_byterange: None,
                discontinuity_key: None,
                discontinuity: false,
                duration: Some(2.0),
                program_date_time: None,
            }],
            "vod",
            4.0,
            0,
        );

        assert!(playlist.contains("#EXT-X-TARGETDURATION:2\n"));
    }
}
