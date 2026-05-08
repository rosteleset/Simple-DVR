use std::collections::HashSet;
use std::path::PathBuf;
use std::process::Command;

fn main() {
    println!("cargo:rustc-check-cfg=cfg(libavcodec_bsf_has_internal)");

    let header = find_bsf_header().unwrap_or_else(|| {
        panic!(
            "libavcodec/bsf.h not found; cannot choose AVBSFContext ABI layout safely"
        )
    });

    println!("cargo:rerun-if-changed={}", header.display());

    let contents = std::fs::read_to_string(&header)
        .unwrap_or_else(|err| panic!("failed to read {}: {err}", header.display()));

    if has_bsf_internal_field(&contents) {
        println!("cargo:rustc-cfg=libavcodec_bsf_has_internal");
    }
}

fn find_bsf_header() -> Option<PathBuf> {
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
        .map(|dir| dir.join("libavcodec").join("bsf.h"))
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
    header.lines().any(|line| {
        let compact = line.split_whitespace().collect::<String>();
        compact == "AVBSFInternal*internal;" || compact == "structAVBSFInternal*internal;"
    })
}
