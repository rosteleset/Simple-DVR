#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILDER="$ROOT_DIR/scripts/build-license-anchor.sh"
KEEP_WORK_DIR=0
ANCHOR_ARGS=()
WORK_DIR=""

usage() {
  cat <<USAGE
Usage: $0 [options] --fingerprint-sha256 HEX --activation-id ID --license-id ID --build-id ID --build-channel CHANNEL [--secret-hex HEX]

Build the license anchor twice from clean Cargo target directories and verify
that both outputs are byte-identical by SHA256.

Options:
  --builder PATH       Anchor builder script. Default: scripts/build-license-anchor.sh.
  --keep-work-dir      Keep temporary build directories for inspection.
  -h, --help           Show this help.

All other arguments are passed to scripts/build-license-anchor.sh. Do not pass
--out-dir; this checker controls separate output directories for each build.
USAGE
}

die() {
  printf '%s: %s\n' "$(basename "$0")" "$*" >&2
  exit 1
}

abs_path() {
  local path="$1"
  if [[ "$path" = /* ]]; then
    printf '%s\n' "$path"
  else
    printf '%s/%s\n' "$(pwd)" "$path"
  fi
}

hash_file() {
  local path="$1"

  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$path" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$path" | awk '{print $1}'
  else
    die "sha256sum or shasum is required"
  fi
}

finish() {
  local status=$?
  if [[ -n "$WORK_DIR" && "$KEEP_WORK_DIR" != "1" ]]; then
    rm -rf "$WORK_DIR"
  elif [[ -n "$WORK_DIR" ]]; then
    printf 'kept_work_dir=%s\n' "$WORK_DIR" >&2
  fi
  exit "$status"
}
trap finish EXIT

while [[ $# -gt 0 ]]; do
  case "$1" in
    --builder)
      BUILDER="${2:-}"
      [[ -n "$BUILDER" ]] || die "--builder requires a value"
      shift 2
      ;;
    --keep-work-dir)
      KEEP_WORK_DIR=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --out-dir)
      die "--out-dir is controlled by this checker"
      ;;
    *)
      ANCHOR_ARGS+=("$1")
      shift
      ;;
  esac
done

BUILDER="$(abs_path "$BUILDER")"
[[ -x "$BUILDER" ]] || die "builder is not executable: $BUILDER"
[[ "${#ANCHOR_ARGS[@]}" -gt 0 ]] || {
  usage >&2
  die "anchor build arguments are required"
}

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/sesame-dvr-anchor-repro.XXXXXX")"

build_once() {
  local label="$1"
  local out_dir="$WORK_DIR/out-$label"
  local target_dir="$WORK_DIR/target-$label"
  local output path

  mkdir -p "$out_dir" "$target_dir"
  output="$(CARGO_TARGET_DIR="$target_dir" "$BUILDER" "${ANCHOR_ARGS[@]}" --out-dir "$out_dir")"
  path="$(printf '%s\n' "$output" | awk 'NF { last=$0 } END { print last }')"

  [[ -f "$path" ]] || die "builder did not produce an anchor file for build $label"
  printf '%s\n' "$path"
}

first_path="$(build_once first)"
second_path="$(build_once second)"
first_sha="$(hash_file "$first_path")"
second_sha="$(hash_file "$second_path")"

printf 'first=%s\n' "$first_path"
printf 'first_sha256=%s\n' "$first_sha"
printf 'second=%s\n' "$second_path"
printf 'second_sha256=%s\n' "$second_sha"

if [[ "$first_sha" != "$second_sha" ]]; then
  printf 'anchor_reproducible=failed\n' >&2
  cmp -l "$first_path" "$second_path" | head -20 >&2 || true
  exit 1
fi

printf 'anchor_reproducible=ok\n'
