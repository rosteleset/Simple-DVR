#!/usr/bin/env bash
set -euo pipefail

BASE_URL="${SESAME_DVR_BASE_URL:-http://127.0.0.1:3000}"
TOKEN="${SESAME_DVR_MANAGEMENT_TOKEN:-}"
ITERATIONS=20
RANGE_SECONDS=3600
BEAM_DURATION_MS=5000
LIMIT=30
OUT=""
INCLUDE_PLAYLISTS=1
CURL_CONNECT_TIMEOUT=10
CURL_MAX_TIME=60

usage() {
  cat <<'USAGE'
Usage:
  scripts/segment-index-live-ab-sample.sh [options]

Options:
  --base-url URL         Sesame DVR base URL. Default: SESAME_DVR_BASE_URL or http://127.0.0.1:3000
  --token TOKEN          Management token. Default: SESAME_DVR_MANAGEMENT_TOKEN.
  --iterations N         SegmentIndex query iterations per camera. Default: 20
  --range-seconds N      Archive range query width. Default: 3600
  --beam-duration-ms N   BEAM profile duration. Default: 5000
  --limit N              BEAM profile grouping limit. Default: 30
  --no-playlists         Skip live/archive playlist generation in SegmentIndex profile.
  --curl-connect-timeout N
                         Curl connect timeout in seconds. Default: 10
  --curl-max-time N      Curl per-request max time in seconds. Default: 60
  --out PATH             Write combined JSON report to path. Default: stdout.
  --help                 Show this help.
USAGE
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --base-url)
      BASE_URL="${2:-}"
      shift 2
      ;;
    --token)
      TOKEN="${2:-}"
      shift 2
      ;;
    --iterations)
      ITERATIONS="${2:-}"
      shift 2
      ;;
    --range-seconds)
      RANGE_SECONDS="${2:-}"
      shift 2
      ;;
    --beam-duration-ms)
      BEAM_DURATION_MS="${2:-}"
      shift 2
      ;;
    --limit)
      LIMIT="${2:-}"
      shift 2
      ;;
    --no-playlists)
      INCLUDE_PLAYLISTS=0
      shift
      ;;
    --curl-connect-timeout)
      CURL_CONNECT_TIMEOUT="${2:-}"
      shift 2
      ;;
    --curl-max-time)
      CURL_MAX_TIME="${2:-}"
      shift 2
      ;;
    --out)
      OUT="${2:-}"
      shift 2
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 64
      ;;
  esac
done

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "Missing required command: $1" >&2
    exit 127
  }
}

urlencode() {
  python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$1"
}

fetch_json() {
  local path="$1"
  local tmp="$2"
  local curl_args=(-fsS --connect-timeout "$CURL_CONNECT_TIMEOUT" --max-time "$CURL_MAX_TIME")

  if [ -n "$TOKEN" ]; then
    curl_args+=(-H "Authorization: Bearer $TOKEN")
  fi

  curl_args+=("$BASE_URL$path" -o "$tmp")

  local rc=0
  curl "${curl_args[@]}" || rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "Failed to fetch $path from $BASE_URL (curl exit $rc)" >&2
    return "$rc"
  fi
}

positive_int() {
  local name="$1"
  local value="$2"
  if ! [[ "$value" =~ ^[0-9]+$ ]] || [ "$value" -le 0 ]; then
    echo "$name must be a positive integer" >&2
    exit 64
  fi
}

positive_number() {
  local name="$1"
  local value="$2"
  python3 - "$name" "$value" <<'PY'
import sys

name, value = sys.argv[1], sys.argv[2]
try:
    parsed = float(value)
except ValueError:
    print(f"{name} must be a positive number", file=sys.stderr)
    sys.exit(64)

if parsed <= 0:
    print(f"{name} must be a positive number", file=sys.stderr)
    sys.exit(64)
PY
}

need_cmd curl
need_cmd python3

positive_int "--iterations" "$ITERATIONS"
positive_int "--range-seconds" "$RANGE_SECONDS"
positive_int "--beam-duration-ms" "$BEAM_DURATION_MS"
positive_int "--limit" "$LIMIT"
positive_number "--curl-connect-timeout" "$CURL_CONNECT_TIMEOUT"
positive_number "--curl-max-time" "$CURL_MAX_TIME"

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/sesame-dvr-segment-index-live.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

segment_query="/api/system/segment_index_profile?iterations=$(urlencode "$ITERATIONS")&range_seconds=$(urlencode "$RANGE_SECONDS")"
if [ "$INCLUDE_PLAYLISTS" = "0" ]; then
  segment_query="${segment_query}&no_playlists=1"
fi

fetch_json "$segment_query" "$TMP_DIR/segment_index.json"
fetch_json "/api/system/beam_profile?duration_ms=$(urlencode "$BEAM_DURATION_MS")&limit=$(urlencode "$LIMIT")" "$TMP_DIR/beam.json"
fetch_json "/api/system/status?cache_ttl_ms=0" "$TMP_DIR/status.json"

python3 - "$TMP_DIR/segment_index.json" "$TMP_DIR/beam.json" "$TMP_DIR/status.json" "$OUT" <<'PY'
import datetime
import json
import os
import sys

segment_path, beam_path, status_path, out_path = sys.argv[1:5]

def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)

report = {
    "schema": "sesame-dvr-segment-index-live-ab-sample-v1",
    "collectedAt": datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0).isoformat(),
    "segmentIndexProfile": load(segment_path).get("segmentIndexProfile"),
    "beamProfile": load(beam_path).get("beamProfile"),
    "system": load(status_path),
}

if out_path:
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(report, f, ensure_ascii=False, indent=2)
        f.write("\n")
    print(f"Wrote SegmentIndex live A/B sample: {out_path}")
else:
    json.dump(report, sys.stdout, ensure_ascii=False, indent=2)
    sys.stdout.write("\n")
PY
