use std::collections::HashSet;
use std::path::PathBuf;
use std::process::Command;

fn main() {
    println!("cargo:rustc-check-cfg=cfg(libavcodec_bsf_has_internal)");
    println!("cargo:rustc-check-cfg=cfg(libavcodec_parameters_has_ch_layout)");

    let bsf_header = find_libavcodec_header("bsf.h").unwrap_or_else(|| {
        panic!("libavcodec/bsf.h not found; cannot choose AVBSFContext ABI layout safely")
    });
    let codec_par_header = find_libavcodec_header("codec_par.h").unwrap_or_else(|| {
        panic!(
            "libavcodec/codec_par.h not found; cannot choose AVCodecParameters ABI layout safely"
        )
    });

    println!("cargo:rerun-if-changed={}", bsf_header.display());
    println!("cargo:rerun-if-changed={}", codec_par_header.display());

    let bsf_contents = std::fs::read_to_string(&bsf_header)
        .unwrap_or_else(|err| panic!("failed to read {}: {err}", bsf_header.display()));
    let codec_par_contents = std::fs::read_to_string(&codec_par_header)
        .unwrap_or_else(|err| panic!("failed to read {}: {err}", codec_par_header.display()));

    if has_bsf_internal_field(&bsf_contents) {
        println!("cargo:rustc-cfg=libavcodec_bsf_has_internal");
    }
    if has_codec_parameters_ch_layout_field(&codec_par_contents) {
        println!("cargo:rustc-cfg=libavcodec_parameters_has_ch_layout");
    }
}

fn find_libavcodec_header(header_name: &str) -> Option<PathBuf> {
    let mut include_dirs = Vec::new();
    let mut seen = HashSet::new();

    for dir in pkg_config_include_dirs("--cflags-only-I") {
        push_unique(&mut include_dirs, &mut seen, dir);
    }

    for dir in pkg_config_include_dirs("--variable=includedir") {
        push_unique(&mut include_dirs, &mut seen, dir);
    }

    for dir in [
        "/usr/include",
        "/usr/local/include",
        "/usr/include/x86_64-linux-gnu",
        "/usr/include/aarch64-linux-gnu",
        "/opt/homebrew/include",
        "/opt/local/include",
    ] {
        push_unique(&mut include_dirs, &mut seen, PathBuf::from(dir));
    }

    include_dirs
        .into_iter()
        .map(|dir| dir.join("libavcodec").join(header_name))
        .find(|path| path.exists())
}

fn push_unique(paths: &mut Vec<PathBuf>, seen: &mut HashSet<PathBuf>, path: PathBuf) {
    if seen.insert(path.clone()) {
        paths.push(path);
    }
}

fn pkg_config_include_dirs(arg: &str) -> Vec<PathBuf> {
    let output = Command::new("pkg-config")
        .args([arg, "libavcodec"])
        .output();

    let Ok(output) = output else {
        return Vec::new();
    };

    if !output.status.success() {
        return Vec::new();
    }

    String::from_utf8_lossy(&output.stdout)
        .split_whitespace()
        .filter_map(|token| token.strip_prefix("-I").or(Some(token)))
        .filter(|token| !token.is_empty())
        .map(PathBuf::from)
        .collect()
}

fn has_bsf_internal_field(header: &str) -> bool {
    struct_has_compact_field(
        header,
        "AVBSFContext",
        &["AVBSFInternal*internal;", "structAVBSFInternal*internal;"],
    )
}

fn has_codec_parameters_ch_layout_field(header: &str) -> bool {
    struct_has_compact_field(header, "AVCodecParameters", &["AVChannelLayoutch_layout;"])
}

fn struct_has_compact_field(header: &str, struct_name: &str, compact_fields: &[&str]) -> bool {
    let start_marker = format!("struct{struct_name}{{");
    let end_marker = format!("}}{struct_name};");
    let mut inside = false;

    for line in header.lines() {
        let compact = line.split_whitespace().collect::<String>();
        if !inside {
            if compact.contains(&start_marker) {
                inside = true;
            }
            continue;
        }

        if compact_fields.iter().any(|field| compact == *field) {
            return true;
        }
        if compact.ends_with(&end_marker) {
            return false;
        }
    }

    false
}
