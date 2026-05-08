#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE_URL="${SESAME_DVR_BASE_URL:-http://127.0.0.1:3000}"
TOKEN="${SESAME_DVR_MANAGEMENT_TOKEN:-}"
DURATION_SECONDS=3600
INTERVAL_SECONDS=60
ITERATIONS=20
RANGE_SECONDS=3600
BEAM_DURATION_MS=5000
LIMIT=30
OUT_DIR=""
SUMMARY_OUT=""
INCLUDE_PLAYLISTS=1
CURL_CONNECT_TIMEOUT=10
CURL_MAX_TIME=60

usage() {
  cat <<'USAGE'
Usage:
  scripts/segment-index-live-soak.sh [options]

Options:
  --base-url URL          Sesame DVR base URL. Default: SESAME_DVR_BASE_URL or http://127.0.0.1:3000
  --token TOKEN           Management token. Default: SESAME_DVR_MANAGEMENT_TOKEN.
  --duration-seconds N    Total soak duration. Default: 3600
  --interval-seconds N    Delay between samples. Default: 60
  --iterations N          SegmentIndex query iterations per camera per sample. Default: 20
  --range-seconds N       Archive range query width. Default: 3600
  --beam-duration-ms N    BEAM profile duration per sample. Default: 5000
  --limit N               BEAM profile grouping limit. Default: 30
  --no-playlists          Skip live/archive playlist generation in SegmentIndex profile.
  --curl-connect-timeout N
                          Curl connect timeout per sample request. Default: 10
  --curl-max-time N       Curl per-request max time. Default: 60
  --out-dir PATH          Directory for per-sample JSON files.
  --summary-out PATH      Summary JSON path. Default: OUT_DIR/summary.json
  --help                  Show this help.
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
    --duration-seconds)
      DURATION_SECONDS="${2:-}"
      shift 2
      ;;
    --interval-seconds)
      INTERVAL_SECONDS="${2:-}"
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
    --out-dir)
      OUT_DIR="${2:-}"
      shift 2
      ;;
    --summary-out)
      SUMMARY_OUT="${2:-}"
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

positive_int() {
  local name="$1"
  local value="$2"
  if ! [[ "$value" =~ ^[0-9]+$ ]] || [ "$value" -le 0 ]; then
    echo "$name must be a positive integer" >&2
    exit 64
  fi
}

need_cmd python3
need_cmd curl

positive_int "--duration-seconds" "$DURATION_SECONDS"
positive_int "--interval-seconds" "$INTERVAL_SECONDS"
positive_int "--iterations" "$ITERATIONS"
positive_int "--range-seconds" "$RANGE_SECONDS"
positive_int "--beam-duration-ms" "$BEAM_DURATION_MS"
positive_int "--limit" "$LIMIT"
positive_int "--curl-connect-timeout" "$CURL_CONNECT_TIMEOUT"
positive_int "--curl-max-time" "$CURL_MAX_TIME"

if [ -z "$OUT_DIR" ]; then
  OUT_DIR="/tmp/sesame-dvr-segment-index-live-soak-$(date -u +%Y%m%dT%H%M%SZ)"
fi

SUMMARY_OUT="${SUMMARY_OUT:-"$OUT_DIR/summary.json"}"
SAMPLES_DIR="$OUT_DIR/samples"
FAILURES_DIR="$OUT_DIR/failures"
mkdir -p "$SAMPLES_DIR" "$FAILURES_DIR"

START_EPOCH="$(date +%s)"
END_EPOCH="$((START_EPOCH + DURATION_SECONDS))"
INDEX=0
FAILURES=0

echo "Writing SegmentIndex live soak samples to $OUT_DIR"

while [ "$(date +%s)" -lt "$END_EPOCH" ]; do
  ts="$(date -u +%Y%m%dT%H%M%SZ)"
  sample_path="$SAMPLES_DIR/${ts}_${INDEX}.json"
  failure_path="$FAILURES_DIR/${ts}_${INDEX}.log"
  args=(
    --base-url "$BASE_URL"
    --iterations "$ITERATIONS"
    --range-seconds "$RANGE_SECONDS"
    --beam-duration-ms "$BEAM_DURATION_MS"
    --limit "$LIMIT"
    --curl-connect-timeout "$CURL_CONNECT_TIMEOUT"
    --curl-max-time "$CURL_MAX_TIME"
    --out "$sample_path"
  )

  if [ -n "$TOKEN" ]; then
    args+=(--token "$TOKEN")
  fi

  if [ "$INCLUDE_PLAYLISTS" = "0" ]; then
    args+=(--no-playlists)
  fi

  if "$ROOT/scripts/segment-index-live-ab-sample.sh" "${args[@]}" >"$failure_path" 2>&1; then
    rm -f "$failure_path"
    echo "sample[$INDEX] ok $sample_path"
  else
    FAILURES=$((FAILURES + 1))
    echo "sample[$INDEX] failed; see $failure_path" >&2
  fi

  INDEX=$((INDEX + 1))
  now="$(date +%s)"
  if [ "$now" -lt "$END_EPOCH" ]; then
    sleep_for="$INTERVAL_SECONDS"
    remaining="$((END_EPOCH - now))"
    if [ "$sleep_for" -gt "$remaining" ]; then
      sleep_for="$remaining"
    fi
    sleep "$sleep_for"
  fi
done

FINISHED_EPOCH="$(date +%s)"

python3 - "$OUT_DIR" "$SUMMARY_OUT" "$FAILURES" "$DURATION_SECONDS" "$INTERVAL_SECONDS" "$START_EPOCH" "$END_EPOCH" "$FINISHED_EPOCH" <<'PY'
import glob
import json
import os
import sys
from datetime import datetime, timezone

(
    out_dir,
    summary_out,
    failures,
    requested_duration_seconds,
    interval_seconds,
    started_epoch,
    requested_end_epoch,
    finished_epoch,
) = (
    sys.argv[1],
    sys.argv[2],
    int(sys.argv[3]),
    int(sys.argv[4]),
    int(sys.argv[5]),
    int(sys.argv[6]),
    int(sys.argv[7]),
    int(sys.argv[8]),
)
sample_paths = sorted(glob.glob(os.path.join(out_dir, "samples", "*.json")))

def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)

def get(data, *path):
    cur = data
    for key in path:
        if isinstance(cur, dict):
            if key not in cur:
                return None
            cur = cur[key]
        elif isinstance(cur, list) and isinstance(key, int):
            if key < 0 or key >= len(cur):
                return None
            cur = cur[key]
        else:
            return None
    return cur

def numbers(values):
    return [v for v in values if isinstance(v, (int, float))]

def segment_index_reductions_sum(sample):
    cameras = get(sample, "segmentIndexProfile", "cameras") or []
    values = numbers(get(camera, "process", "reductionsDelta") for camera in cameras)
    return sum(values) if values else None

samples = []
for path in sample_paths:
    try:
        sample = load(path)
        sample["_path"] = path
        samples.append(sample)
    except Exception as exc:
        failures += 1
        print(f"failed to read sample {path}: {exc}", file=sys.stderr)

native_missing = numbers(
    get(s, "segmentIndexProfile", "summary", "nativeResourceMissing") for s in samples
)
entries_p99 = numbers(
    get(s, "segmentIndexProfile", "summary", "operationTotals", "entries_in_range", "p99Us")
    for s in samples
)
beam_reductions = numbers(
    get(s, "beamProfile", "totalReductionsPerSecond") for s in samples
)
segment_reductions = numbers(segment_index_reductions_sum(s) for s in samples)
versions = sorted(
    {
        str(get(s, "system", "version", "buildId") or get(s, "system", "host", "version") or "")
        for s in samples
        if get(s, "system") is not None
    }
)

summary = {
    "schema": "sesame-dvr-segment-index-live-soak-summary-v1",
    "summarizedAt": datetime.now(timezone.utc).replace(microsecond=0).isoformat(),
    "outDir": out_dir,
    "summaryOut": summary_out,
    "requestedDurationSeconds": requested_duration_seconds,
    "intervalSeconds": interval_seconds,
    "startedEpoch": started_epoch,
    "requestedEndEpoch": requested_end_epoch,
    "finishedEpoch": finished_epoch,
    "observedDurationSeconds": max(finished_epoch - started_epoch, 0),
    "completedRequestedWindow": finished_epoch >= requested_end_epoch,
    "samples": len(samples),
    "failures": failures,
    "sampleFiles": sample_paths,
    "versionValues": [value for value in versions if value],
    "nativeResourceMissingMax": max(native_missing) if native_missing else None,
    "entriesInRangeP99UsMax": max(entries_p99) if entries_p99 else None,
    "segmentIndexReductionsDeltaMax": max(segment_reductions) if segment_reductions else None,
    "segmentIndexReductionsDeltaAvg": (sum(segment_reductions) / len(segment_reductions)) if segment_reductions else None,
    "beamReductionsPerSecondMax": max(beam_reductions) if beam_reductions else None,
    "beamReductionsPerSecondAvg": (sum(beam_reductions) / len(beam_reductions)) if beam_reductions else None,
    "firstSampleAt": get(samples[0], "collectedAt") if samples else None,
    "lastSampleAt": get(samples[-1], "collectedAt") if samples else None,
}

os.makedirs(os.path.dirname(os.path.abspath(summary_out)), exist_ok=True)
with open(summary_out, "w", encoding="utf-8") as f:
    json.dump(summary, f, ensure_ascii=False, indent=2)
    f.write("\n")

print(f"Wrote SegmentIndex live soak summary: {summary_out}")

if failures:
    sys.exit(2)

if summary["nativeResourceMissingMax"] not in (0, None):
    sys.exit(3)
PY
