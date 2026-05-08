#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

BASE_URL="${SESAME_DVR_BASE_URL:-http://127.0.0.1:3000}"
TOKEN="${SESAME_DVR_MANAGEMENT_TOKEN:-}"
OUT_DIR=""
BASELINE=""
ITERATIONS=40
RANGE_SECONDS=3600
BEAM_DURATION_MS=5000
LIMIT=30
SOAK_DURATION_SECONDS=0
SOAK_INTERVAL_SECONDS=300
ANCHOR_MODE=skip
ANCHOR_ENTRIES=10000
ANCHOR_ITERATIONS=200
ANCHOR_NOISE_MULTIPLE=2.0
ANCHOR_NOISE_FLOOR_US=100
INCLUDE_PLAYLISTS=1
ALLOW_MISSING_REDUCTIONS=0
CURL_CONNECT_TIMEOUT=10
CURL_MAX_TIME=60

SAMPLE_STATUS="not_run"
SAMPLE_EXIT=""
SOAK_STATUS="skipped"
SOAK_EXIT=""
ANCHOR_STATUS="skipped"
ANCHOR_EXIT=""
ACCEPTANCE_STATUS="skipped"
ACCEPTANCE_EXIT=""
SOAK_ACCEPTANCE_STATUS="skipped"
SOAK_ACCEPTANCE_EXIT=""
OVERALL_EXIT=0

usage() {
  cat <<'USAGE'
Usage:
  scripts/segment-index-production-evidence.sh [options]

Options:
  --base-url URL                  Sesame DVR base URL. Default: SESAME_DVR_BASE_URL or http://127.0.0.1:3000
  --token TOKEN                   Management token. Default: SESAME_DVR_MANAGEMENT_TOKEN.
  --out-dir PATH                  Evidence output directory. Default: /tmp/sesame-dvr-segment-index-evidence-<UTC>
  --baseline PATH                 Baseline live sample or soak summary JSON for acceptance comparison.
  --iterations N                  SegmentIndex query iterations per camera. Default: 40
  --range-seconds N               Archive range query width. Default: 3600
  --beam-duration-ms N            BEAM profile duration. Default: 5000
  --limit N                       BEAM profile grouping limit. Default: 30
  --soak-duration-seconds N       Optional live soak duration. Default: 0 (skip)
  --soak-interval-seconds N       Delay between soak samples. Default: 300
  --with-anchor-overhead          Require anchor overhead report. Fails if local build toolchain is missing.
                                   Also fails when withinNoise.ok is not true.
  --auto-anchor-overhead          Run anchor overhead only when cargo and mix are available.
  --skip-anchor-overhead          Do not run anchor overhead report.
  --anchor-entries N              Anchor overhead synthetic entry count. Default: 10000
  --anchor-iterations N           Anchor overhead measured iterations. Default: 200
  --anchor-noise-multiple N       Allowed overhead vs core/core noise. Default: 2.0
  --anchor-noise-floor-us N       Minimum allowed overhead floor in microseconds. Default: 100
  --no-playlists                  Skip live/archive playlist generation in SegmentIndex profile.
  --allow-missing-reductions      Pass through to acceptance checker.
  --curl-connect-timeout N        Curl connect timeout for live API requests. Default: 10
  --curl-max-time N               Curl per-request max time for live API requests. Default: 60
  --help                          Show this help.

By default anchor overhead is skipped, because it must be collected on the
production-like CPU you want to certify. Use --with-anchor-overhead for a hard
acceptance run, or --auto-anchor-overhead for local preparatory bundles.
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
    --out-dir)
      OUT_DIR="${2:-}"
      shift 2
      ;;
    --baseline)
      BASELINE="${2:-}"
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
    --soak-duration-seconds)
      SOAK_DURATION_SECONDS="${2:-}"
      shift 2
      ;;
    --soak-interval-seconds)
      SOAK_INTERVAL_SECONDS="${2:-}"
      shift 2
      ;;
    --with-anchor-overhead)
      ANCHOR_MODE=require
      shift
      ;;
    --auto-anchor-overhead)
      ANCHOR_MODE=auto
      shift
      ;;
    --skip-anchor-overhead)
      ANCHOR_MODE=skip
      shift
      ;;
    --anchor-entries)
      ANCHOR_ENTRIES="${2:-}"
      shift 2
      ;;
    --anchor-iterations)
      ANCHOR_ITERATIONS="${2:-}"
      shift 2
      ;;
    --anchor-noise-multiple)
      ANCHOR_NOISE_MULTIPLE="${2:-}"
      shift 2
      ;;
    --anchor-noise-floor-us)
      ANCHOR_NOISE_FLOOR_US="${2:-}"
      shift 2
      ;;
    --no-playlists)
      INCLUDE_PLAYLISTS=0
      shift
      ;;
    --allow-missing-reductions)
      ALLOW_MISSING_REDUCTIONS=1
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

non_negative_int() {
  local name="$1"
  local value="$2"
  if ! [[ "$value" =~ ^[0-9]+$ ]]; then
    echo "$name must be a non-negative integer" >&2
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

record_exit() {
  local rc="$1"
  if [ "$rc" -ne 0 ] && [ "$OVERALL_EXIT" -eq 0 ]; then
    OVERALL_EXIT="$rc"
  fi
}

write_manifest() {
  local overall_status="$1"
  local manifest_path="$OUT_DIR/manifest.json"

  OVERALL_STATUS="$overall_status" \
  ROOT="$ROOT" \
  BASE_URL="$BASE_URL" \
  TOKEN_CONFIGURED="$([ -n "$TOKEN" ] && echo true || echo false)" \
  OUT_DIR="$OUT_DIR" \
  BASELINE="$BASELINE" \
  SAMPLE_PATH="$OUT_DIR/live-sample.json" \
  SAMPLE_LOG="$OUT_DIR/live-sample.log" \
  SOAK_DIR="$OUT_DIR/live-soak" \
  SOAK_SUMMARY="$OUT_DIR/live-soak/summary.json" \
  SOAK_LOG="$OUT_DIR/live-soak.log" \
  ANCHOR_PATH="$OUT_DIR/anchor-overhead.json" \
  ANCHOR_LOG="$OUT_DIR/anchor-overhead.log" \
  ACCEPTANCE_PATH="$OUT_DIR/live-acceptance.json" \
  ACCEPTANCE_LOG="$OUT_DIR/live-acceptance.log" \
  SOAK_ACCEPTANCE_PATH="$OUT_DIR/live-soak-acceptance.json" \
  SOAK_ACCEPTANCE_LOG="$OUT_DIR/live-soak-acceptance.log" \
  MANIFEST_PATH="$manifest_path" \
  SAMPLE_STATUS="$SAMPLE_STATUS" \
  SAMPLE_EXIT="$SAMPLE_EXIT" \
  SOAK_STATUS="$SOAK_STATUS" \
  SOAK_EXIT="$SOAK_EXIT" \
  ANCHOR_STATUS="$ANCHOR_STATUS" \
  ANCHOR_EXIT="$ANCHOR_EXIT" \
  ACCEPTANCE_STATUS="$ACCEPTANCE_STATUS" \
  ACCEPTANCE_EXIT="$ACCEPTANCE_EXIT" \
  SOAK_ACCEPTANCE_STATUS="$SOAK_ACCEPTANCE_STATUS" \
  SOAK_ACCEPTANCE_EXIT="$SOAK_ACCEPTANCE_EXIT" \
  ITERATIONS="$ITERATIONS" \
  RANGE_SECONDS="$RANGE_SECONDS" \
  BEAM_DURATION_MS="$BEAM_DURATION_MS" \
  LIMIT="$LIMIT" \
  SOAK_DURATION_SECONDS="$SOAK_DURATION_SECONDS" \
  SOAK_INTERVAL_SECONDS="$SOAK_INTERVAL_SECONDS" \
  ANCHOR_MODE="$ANCHOR_MODE" \
  ANCHOR_ENTRIES="$ANCHOR_ENTRIES" \
  ANCHOR_ITERATIONS="$ANCHOR_ITERATIONS" \
  ANCHOR_NOISE_MULTIPLE="$ANCHOR_NOISE_MULTIPLE" \
  ANCHOR_NOISE_FLOOR_US="$ANCHOR_NOISE_FLOOR_US" \
  INCLUDE_PLAYLISTS="$INCLUDE_PLAYLISTS" \
  ALLOW_MISSING_REDUCTIONS="$ALLOW_MISSING_REDUCTIONS" \
  CURL_CONNECT_TIMEOUT="$CURL_CONNECT_TIMEOUT" \
  CURL_MAX_TIME="$CURL_MAX_TIME" \
  python3 - <<'PY'
import datetime
import json
import os


def optional_int(value):
    if value == "":
        return None
    return int(value)


def file_entry(role, path):
    if role == "manifest":
        return {
            "role": role,
            "path": path or None,
            "exists": True,
            "bytes": None,
        }

    exists = bool(path) and os.path.exists(path)
    return {
        "role": role,
        "path": path or None,
        "exists": exists,
        "bytes": os.path.getsize(path) if exists and os.path.isfile(path) else None,
    }


env = os.environ
manifest = {
    "schema": "sesame-dvr-segment-index-production-evidence-v1",
    "writtenAt": datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0).isoformat(),
    "status": env["OVERALL_STATUS"],
    "root": env["ROOT"],
    "baseUrl": env["BASE_URL"],
    "tokenConfigured": env["TOKEN_CONFIGURED"] == "true",
    "outDir": env["OUT_DIR"],
    "baseline": env["BASELINE"] or None,
    "options": {
        "iterations": int(env["ITERATIONS"]),
        "rangeSeconds": int(env["RANGE_SECONDS"]),
        "beamDurationMs": int(env["BEAM_DURATION_MS"]),
        "limit": int(env["LIMIT"]),
        "soakDurationSeconds": int(env["SOAK_DURATION_SECONDS"]),
        "soakIntervalSeconds": int(env["SOAK_INTERVAL_SECONDS"]),
        "anchorMode": env["ANCHOR_MODE"],
        "anchorEntries": int(env["ANCHOR_ENTRIES"]),
        "anchorIterations": int(env["ANCHOR_ITERATIONS"]),
        "anchorNoiseMultiple": float(env["ANCHOR_NOISE_MULTIPLE"]),
        "anchorNoiseFloorUs": int(env["ANCHOR_NOISE_FLOOR_US"]),
        "includePlaylists": env["INCLUDE_PLAYLISTS"] == "1",
        "allowMissingReductions": env["ALLOW_MISSING_REDUCTIONS"] == "1",
        "curlConnectTimeout": int(env["CURL_CONNECT_TIMEOUT"]),
        "curlMaxTime": int(env["CURL_MAX_TIME"]),
    },
    "phases": {
        "liveSample": {
            "status": env["SAMPLE_STATUS"],
            "exitCode": optional_int(env["SAMPLE_EXIT"]),
        },
        "liveSoak": {
            "status": env["SOAK_STATUS"],
            "exitCode": optional_int(env["SOAK_EXIT"]),
        },
        "anchorOverhead": {
            "status": env["ANCHOR_STATUS"],
            "exitCode": optional_int(env["ANCHOR_EXIT"]),
        },
        "acceptance": {
            "status": env["ACCEPTANCE_STATUS"],
            "exitCode": optional_int(env["ACCEPTANCE_EXIT"]),
        },
        "soakAcceptance": {
            "status": env["SOAK_ACCEPTANCE_STATUS"],
            "exitCode": optional_int(env["SOAK_ACCEPTANCE_EXIT"]),
        },
    },
    "files": [
        file_entry("manifest", env["MANIFEST_PATH"]),
        file_entry("liveSample", env["SAMPLE_PATH"]),
        file_entry("liveSampleLog", env["SAMPLE_LOG"]),
        file_entry("liveSoakSummary", env["SOAK_SUMMARY"]),
        file_entry("liveSoakLog", env["SOAK_LOG"]),
        file_entry("anchorOverhead", env["ANCHOR_PATH"]),
        file_entry("anchorOverheadLog", env["ANCHOR_LOG"]),
        file_entry("acceptance", env["ACCEPTANCE_PATH"]),
        file_entry("acceptanceLog", env["ACCEPTANCE_LOG"]),
        file_entry("soakAcceptance", env["SOAK_ACCEPTANCE_PATH"]),
        file_entry("soakAcceptanceLog", env["SOAK_ACCEPTANCE_LOG"]),
    ],
}

os.makedirs(os.path.dirname(os.path.abspath(env["MANIFEST_PATH"])), exist_ok=True)
with open(env["MANIFEST_PATH"], "w", encoding="utf-8") as handle:
    json.dump(manifest, handle, ensure_ascii=False, indent=2)
    handle.write("\n")

print(f"Wrote SegmentIndex production evidence manifest: {env['MANIFEST_PATH']}")
PY
}

need_cmd python3

positive_int "--iterations" "$ITERATIONS"
positive_int "--range-seconds" "$RANGE_SECONDS"
positive_int "--beam-duration-ms" "$BEAM_DURATION_MS"
positive_int "--limit" "$LIMIT"
non_negative_int "--soak-duration-seconds" "$SOAK_DURATION_SECONDS"
positive_int "--soak-interval-seconds" "$SOAK_INTERVAL_SECONDS"
positive_int "--anchor-entries" "$ANCHOR_ENTRIES"
positive_int "--anchor-iterations" "$ANCHOR_ITERATIONS"
positive_number "--anchor-noise-multiple" "$ANCHOR_NOISE_MULTIPLE"
non_negative_int "--anchor-noise-floor-us" "$ANCHOR_NOISE_FLOOR_US"
positive_int "--curl-connect-timeout" "$CURL_CONNECT_TIMEOUT"
positive_int "--curl-max-time" "$CURL_MAX_TIME"

if [ -z "$OUT_DIR" ]; then
  OUT_DIR="/tmp/sesame-dvr-segment-index-evidence-$(date -u +%Y%m%dT%H%M%SZ)"
fi

mkdir -p "$OUT_DIR"

echo "Writing SegmentIndex production evidence to $OUT_DIR"

sample_args=(
  --base-url "$BASE_URL"
  --iterations "$ITERATIONS"
  --range-seconds "$RANGE_SECONDS"
  --beam-duration-ms "$BEAM_DURATION_MS"
  --limit "$LIMIT"
  --curl-connect-timeout "$CURL_CONNECT_TIMEOUT"
  --curl-max-time "$CURL_MAX_TIME"
  --out "$OUT_DIR/live-sample.json"
)

if [ -n "$TOKEN" ]; then
  sample_args+=(--token "$TOKEN")
fi

if [ "$INCLUDE_PLAYLISTS" = "0" ]; then
  sample_args+=(--no-playlists)
fi

SAMPLE_STATUS="running"
set +e
"$ROOT/scripts/segment-index-live-ab-sample.sh" "${sample_args[@]}" >"$OUT_DIR/live-sample.log" 2>&1
rc=$?
set -e
SAMPLE_EXIT="$rc"
if [ "$rc" -eq 0 ]; then
  SAMPLE_STATUS="ok"
  echo "live sample ok: $OUT_DIR/live-sample.json"
else
  SAMPLE_STATUS="error"
  echo "live sample failed; see $OUT_DIR/live-sample.log" >&2
  record_exit "$rc"
fi

if [ "$SOAK_DURATION_SECONDS" -gt 0 ]; then
  soak_args=(
    --base-url "$BASE_URL"
    --duration-seconds "$SOAK_DURATION_SECONDS"
    --interval-seconds "$SOAK_INTERVAL_SECONDS"
    --iterations "$ITERATIONS"
    --range-seconds "$RANGE_SECONDS"
    --beam-duration-ms "$BEAM_DURATION_MS"
    --limit "$LIMIT"
    --curl-connect-timeout "$CURL_CONNECT_TIMEOUT"
    --curl-max-time "$CURL_MAX_TIME"
    --out-dir "$OUT_DIR/live-soak"
  )

  if [ -n "$TOKEN" ]; then
    soak_args+=(--token "$TOKEN")
  fi

  if [ "$INCLUDE_PLAYLISTS" = "0" ]; then
    soak_args+=(--no-playlists)
  fi

  SOAK_STATUS="running"
  set +e
  "$ROOT/scripts/segment-index-live-soak.sh" "${soak_args[@]}" >"$OUT_DIR/live-soak.log" 2>&1
  rc=$?
  set -e
  SOAK_EXIT="$rc"
  if [ "$rc" -eq 0 ]; then
    SOAK_STATUS="ok"
    echo "live soak ok: $OUT_DIR/live-soak/summary.json"
  else
    SOAK_STATUS="error"
    echo "live soak failed; see $OUT_DIR/live-soak.log" >&2
    record_exit "$rc"
  fi
fi

if [ "$ANCHOR_MODE" != "skip" ]; then
  if command -v cargo >/dev/null 2>&1 && command -v mix >/dev/null 2>&1; then
    anchor_args=(
      --entries "$ANCHOR_ENTRIES"
      --iterations "$ANCHOR_ITERATIONS"
      --noise-multiple "$ANCHOR_NOISE_MULTIPLE"
      --noise-floor-us "$ANCHOR_NOISE_FLOOR_US"
      --json-out "$OUT_DIR/anchor-overhead.json"
    )

    if [ "$ANCHOR_MODE" = "require" ]; then
      anchor_args+=(--require-within-noise)
    fi

    ANCHOR_STATUS="running"
    set +e
    "$ROOT/scripts/segment-index-anchor-overhead.sh" "${anchor_args[@]}" >"$OUT_DIR/anchor-overhead.log" 2>&1
    rc=$?
    set -e
    ANCHOR_EXIT="$rc"
    if [ "$rc" -eq 0 ]; then
      ANCHOR_STATUS="ok"
      echo "anchor overhead ok: $OUT_DIR/anchor-overhead.json"
    else
      ANCHOR_STATUS="error"
      echo "anchor overhead failed; see $OUT_DIR/anchor-overhead.log" >&2
      record_exit "$rc"
    fi
  elif [ "$ANCHOR_MODE" = "require" ]; then
    ANCHOR_STATUS="error"
    ANCHOR_EXIT=127
    echo "anchor overhead requires cargo and mix in PATH" >&2
    record_exit 127
  else
    ANCHOR_STATUS="skipped_missing_toolchain"
    echo "anchor overhead skipped: cargo or mix is unavailable"
  fi
fi

if [ -n "$BASELINE" ]; then
  if [ "$SAMPLE_STATUS" = "ok" ]; then
    acceptance_args=(
      --baseline "$BASELINE"
      --candidate "$OUT_DIR/live-sample.json"
      --out "$OUT_DIR/live-acceptance.json"
    )

    if [ "$ALLOW_MISSING_REDUCTIONS" = "1" ]; then
      acceptance_args+=(--allow-missing-reductions)
    fi

    ACCEPTANCE_STATUS="running"
    set +e
    "$ROOT/scripts/segment-index-live-ab-acceptance.py" "${acceptance_args[@]}" >"$OUT_DIR/live-acceptance.log" 2>&1
    rc=$?
    set -e
    ACCEPTANCE_EXIT="$rc"
    if [ "$rc" -eq 0 ]; then
      ACCEPTANCE_STATUS="ok"
      echo "acceptance ok: $OUT_DIR/live-acceptance.json"
    else
      ACCEPTANCE_STATUS="error"
      echo "acceptance failed; see $OUT_DIR/live-acceptance.log" >&2
      record_exit "$rc"
    fi
  else
    ACCEPTANCE_STATUS="skipped_dependency_failed"
    echo "acceptance skipped: live sample did not complete" >&2
  fi

  if [ "$SOAK_DURATION_SECONDS" -gt 0 ]; then
    if [ "$SOAK_STATUS" = "ok" ]; then
      min_soak_samples="$(((SOAK_DURATION_SECONDS + SOAK_INTERVAL_SECONDS - 1) / SOAK_INTERVAL_SECONDS))"

      soak_acceptance_args=(
        --baseline "$BASELINE"
        --candidate "$OUT_DIR/live-soak/summary.json"
        --min-duration-seconds "$SOAK_DURATION_SECONDS"
        --min-samples "$min_soak_samples"
        --require-single-version
        --out "$OUT_DIR/live-soak-acceptance.json"
      )

      if [ "$ALLOW_MISSING_REDUCTIONS" = "1" ]; then
        soak_acceptance_args+=(--allow-missing-reductions)
      fi

      SOAK_ACCEPTANCE_STATUS="running"
      set +e
      "$ROOT/scripts/segment-index-live-ab-acceptance.py" "${soak_acceptance_args[@]}" >"$OUT_DIR/live-soak-acceptance.log" 2>&1
      rc=$?
      set -e
      SOAK_ACCEPTANCE_EXIT="$rc"
      if [ "$rc" -eq 0 ]; then
        SOAK_ACCEPTANCE_STATUS="ok"
        echo "soak acceptance ok: $OUT_DIR/live-soak-acceptance.json"
      else
        SOAK_ACCEPTANCE_STATUS="error"
        echo "soak acceptance failed; see $OUT_DIR/live-soak-acceptance.log" >&2
        record_exit "$rc"
      fi
    else
      SOAK_ACCEPTANCE_STATUS="skipped_dependency_failed"
      echo "soak acceptance skipped: live soak did not complete" >&2
    fi
  fi
fi

if [ "$OVERALL_EXIT" -eq 0 ]; then
  write_manifest "ok"
else
  write_manifest "error"
fi

exit "$OVERALL_EXIT"
