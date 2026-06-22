#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  sesame-dvr-clean-storage-garbage.sh [--apply] [--min-age-minutes N] [--max-files N] ROOT...

Safely cleans storage leftovers under ROOT/segments:
  - orphan *.native-*.tmp files older than min age
  - legacy .camera_index.*-catalog-shard-*.term files only when matching .cidx exists

By default the script is a dry run. Pass --apply to delete.
It re-execs itself under nice/ionice unless SESAME_DVR_CLEANUP_LOW_PRIORITY=0.

Examples:
  scripts/sesame-dvr-clean-storage-garbage.sh /dvr/hdd01 /dvr/hdd02
  scripts/sesame-dvr-clean-storage-garbage.sh --apply /dvr/hdd{01..12}
USAGE
}

apply=0
min_age_minutes="${SESAME_DVR_STORAGE_GARBAGE_MIN_AGE_MINUTES:-120}"
max_files="${SESAME_DVR_STORAGE_GARBAGE_MAX_FILES:-5000}"
roots=()
original_args=("$@")

while [[ $# -gt 0 ]]; do
  case "$1" in
    --apply)
      apply=1
      shift
      ;;
    --min-age-minutes)
      min_age_minutes="${2:-}"
      shift 2
      ;;
    --max-files)
      max_files="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      roots+=("$@")
      break
      ;;
    -*)
      echo "unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
    *)
      roots+=("$1")
      shift
      ;;
  esac
done

if [[ "${SESAME_DVR_CLEANUP_LOW_PRIORITY:-1}" != "0" && "${SESAME_DVR_CLEANUP_LOW_PRIORITY_ACTIVE:-0}" != "1" ]]; then
  export SESAME_DVR_CLEANUP_LOW_PRIORITY_ACTIVE=1

  if command -v ionice >/dev/null 2>&1; then
    exec nice -n 19 ionice -c3 "$0" "${original_args[@]}"
  else
    exec nice -n 19 "$0" "${original_args[@]}"
  fi
fi

if [[ ${#roots[@]} -eq 0 ]]; then
  echo "no storage roots passed" >&2
  usage >&2
  exit 2
fi

case "$min_age_minutes" in
  ''|*[!0-9]*)
    echo "--min-age-minutes must be a non-negative integer" >&2
    exit 2
    ;;
esac

case "$max_files" in
  ''|*[!0-9]*)
    echo "--max-files must be a positive integer" >&2
    exit 2
    ;;
esac

if [[ "$max_files" -le 0 ]]; then
  echo "--max-files must be greater than zero" >&2
  exit 2
fi

deleted=0
bytes=0
native_seen=0
legacy_seen=0
legacy_skipped_without_cidx=0

delete_file() {
  local path="$1"
  local size
  size="$(stat -c '%s' -- "$path" 2>/dev/null || echo 0)"

  if [[ "$apply" == "1" ]]; then
    rm -f -- "$path"
    printf 'deleted %s bytes=%s\n' "$path" "$size"
  else
    printf 'would_delete %s bytes=%s\n' "$path" "$size"
  fi

  deleted=$((deleted + 1))
  bytes=$((bytes + size))
}

limit_reached() {
  [[ "$deleted" -ge "$max_files" ]]
}

for root in "${roots[@]}"; do
  segments="$root/segments"
  [[ -d "$segments" ]] || continue

  while IFS= read -r -d '' path; do
    native_seen=$((native_seen + 1))
    delete_file "$path"
    limit_reached && break 2
  done < <(find "$segments" -type f -name '*.native-*.tmp' -mmin "+$min_age_minutes" -print0)

  while IFS= read -r -d '' path; do
    legacy_seen=$((legacy_seen + 1))
    dir="$(dirname -- "$path")"
    file="$(basename -- "$path")"
    rest="${file#.camera_index.}"
    writer_id="${rest%%-catalog-shard-*}"
    cidx="$dir/.camera_index.${writer_id}.cidx"

    if [[ -f "$cidx" ]]; then
      delete_file "$path"
      limit_reached && break 2
    else
      legacy_skipped_without_cidx=$((legacy_skipped_without_cidx + 1))
    fi
  done < <(
    find "$segments" \
      -mindepth 2 \
      -maxdepth 2 \
      -type f \
      -name '.camera_index.*-catalog-shard-*.term' \
      -mmin "+$min_age_minutes" \
      -print0
  )
done

mode="dry_run"
[[ "$apply" == "1" ]] && mode="apply"

printf 'summary mode=%s deleted_or_matched=%s bytes=%s native_seen=%s legacy_seen=%s legacy_skipped_without_cidx=%s max_files=%s\n' \
  "$mode" "$deleted" "$bytes" "$native_seen" "$legacy_seen" "$legacy_skipped_without_cidx" "$max_files"
