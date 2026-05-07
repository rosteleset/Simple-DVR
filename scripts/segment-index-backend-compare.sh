#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SEGMENTS=10000
ITERATIONS=200
DURATION=4
LIVE_WINDOW=60
RANGE_SECONDS=3600
TIMEOUT_MS=60000
OUT_DIR=""
SUMMARY_OUT=""
MIX_ENV="${MIX_ENV:-test}"

usage() {
  cat <<'USAGE'
Usage:
  scripts/segment-index-backend-compare.sh [options]

Options:
  --segments N       Synthetic segment count. Default: 10000
  --iterations N     Query iterations per measured operation. Default: 200
  --duration SEC     Segment duration seconds. Default: 4
  --live-window N    live_entries window. Default: 60
  --range-seconds N  entries_in_range query width. Default: 3600
  --timeout-ms N     Initial index timeout. Default: 60000
  --out-dir PATH     Directory for elixir/native/summary JSON outputs.
  --summary-out PATH Summary JSON path. Default: OUT_DIR/summary.json
  --mix-env NAME     MIX_ENV for benchmark runs. Default: test
  --help             Show this help.
USAGE
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "Missing required command: $1" >&2
    exit 127
  }
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --segments)
      SEGMENTS="${2:-}"
      shift 2
      ;;
    --iterations)
      ITERATIONS="${2:-}"
      shift 2
      ;;
    --duration)
      DURATION="${2:-}"
      shift 2
      ;;
    --live-window)
      LIVE_WINDOW="${2:-}"
      shift 2
      ;;
    --range-seconds)
      RANGE_SECONDS="${2:-}"
      shift 2
      ;;
    --timeout-ms)
      TIMEOUT_MS="${2:-}"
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
    --mix-env)
      MIX_ENV="${2:-}"
      shift 2
      ;;
    --help)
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

need_cmd mix
need_cmd python3

if [ -z "$OUT_DIR" ]; then
  OUT_DIR="/tmp/sesame-dvr-segment-index-ab-$(date -u +%Y%m%dT%H%M%SZ)"
fi

mkdir -p "$OUT_DIR"

ELIXIR_JSON="$OUT_DIR/elixir.json"
NATIVE_JSON="$OUT_DIR/native.json"
SUMMARY_OUT="${SUMMARY_OUT:-"$OUT_DIR/summary.json"}"

BENCH_ARGS=(
  --segments "$SEGMENTS"
  --iterations "$ITERATIONS"
  --duration "$DURATION"
  --live-window "$LIVE_WINDOW"
  --range-seconds "$RANGE_SECONDS"
  --timeout-ms "$TIMEOUT_MS"
)

echo "Running SegmentIndex benchmark backend=elixir"
(
  cd "$ROOT"
  MIX_ENV="$MIX_ENV" mix run --no-start scripts/segment-index-benchmark.exs \
    --backend elixir \
    "${BENCH_ARGS[@]}" \
    --json-out "$ELIXIR_JSON"
)

echo "Running SegmentIndex benchmark backend=native"
(
  cd "$ROOT"
  MIX_ENV="$MIX_ENV" mix run --no-start scripts/segment-index-benchmark.exs \
    --backend native \
    "${BENCH_ARGS[@]}" \
    --json-out "$NATIVE_JSON"
)

python3 - "$ELIXIR_JSON" "$NATIVE_JSON" "$SUMMARY_OUT" <<'PY'
import datetime
import json
import sys

elixir_path, native_path, summary_path = sys.argv[1:4]

with open(elixir_path, encoding="utf-8") as f:
    elixir = json.load(f)

with open(native_path, encoding="utf-8") as f:
    native = json.load(f)

def get(data, *path):
    current = data
    for key in path:
        current = current[key]
    return current

def ratio(native_value, elixir_value):
    if not isinstance(native_value, (int, float)) or not isinstance(elixir_value, (int, float)):
        return None
    if elixir_value == 0:
        return None
    return native_value / elixir_value

def query_summary(name):
    elixir_query = get(elixir, "queries", name)
    native_query = get(native, "queries", name)
    keys = ["minUs", "p50Us", "p95Us", "p99Us", "maxUs", "avgUs", "processReductionsDelta"]
    return {
        key: {
            "elixir": elixir_query.get(key),
            "native": native_query.get(key),
            "nativeToElixir": ratio(native_query.get(key), elixir_query.get(key)),
        }
        for key in keys
    }

compatibility = {
    "totalCountEqual": get(elixir, "initialRefresh", "totalCount")
    == get(native, "initialRefresh", "totalCount"),
    "rangesEqual": get(elixir, "initialRefresh", "ranges")
    == get(native, "initialRefresh", "ranges"),
    "entriesArraySizeEqual": get(elixir, "process", "entriesArraySize")
    == get(native, "process", "entriesArraySize"),
}

summary = {
    "schema": "sesame-dvr-segment-index-backend-compare-v1",
    "comparedAt": datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0).isoformat(),
    "outputs": {
        "elixir": elixir_path,
        "native": native_path,
        "summary": summary_path,
    },
    "options": {
        "elixir": elixir.get("options"),
        "native": native.get("options"),
    },
    "compatibility": compatibility,
    "initialRefreshMs": {
        "elixir": get(elixir, "initialRefresh", "ms"),
        "native": get(native, "initialRefresh", "ms"),
        "nativeToElixir": ratio(get(native, "initialRefresh", "ms"), get(elixir, "initialRefresh", "ms")),
    },
    "queries": {
        "liveEntries": query_summary("liveEntries"),
        "entriesInRange": query_summary("entriesInRange"),
        "ranges": query_summary("ranges"),
    },
    "process": {
        "memoryBytes": {
            "elixir": get(elixir, "process", "after", "memoryBytes"),
            "native": get(native, "process", "after", "memoryBytes"),
            "nativeToElixir": ratio(
                get(native, "process", "after", "memoryBytes"),
                get(elixir, "process", "after", "memoryBytes"),
            ),
        }
    },
}

with open(summary_path, "w", encoding="utf-8") as f:
    json.dump(summary, f, ensure_ascii=False, indent=2)
    f.write("\n")

if not all(compatibility.values()):
    print(json.dumps(summary["compatibility"], indent=2), file=sys.stderr)
    sys.exit(2)

print(f"Wrote SegmentIndex backend comparison: {summary_path}")
PY

echo "Elixir JSON: $ELIXIR_JSON"
echo "Native JSON: $NATIVE_JSON"
echo "Summary JSON: $SUMMARY_OUT"
