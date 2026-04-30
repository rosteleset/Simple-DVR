#!/usr/bin/env bash
set -euo pipefail

RBT_HOST="${RBT_HOST:-rbt}"
SERVICE="${SERVICE:-simple-media-server}"
DVR_ROOT="${DVR_ROOT:-/var/dvr}"
PORT="${PORT:-3000}"
WAIT_SECONDS="${WAIT_SECONDS:-45}"
CAMERAS="${CAMERAS:-}"
CONFIG_PATH="${CONFIG_PATH:-/opt/dvr-server/config.json}"
TMP_DIR="${TMP_DIR:-/tmp}"

quote() {
  printf "%q" "$1"
}

ssh "$RBT_HOST" \
  "SERVICE=$(quote "$SERVICE") DVR_ROOT=$(quote "$DVR_ROOT") PORT=$(quote "$PORT") WAIT_SECONDS=$(quote "$WAIT_SECONDS") CAMERAS=$(quote "$CAMERAS") CONFIG_PATH=$(quote "$CONFIG_PATH") TMP_DIR=$(quote "$TMP_DIR") bash -s" <<'REMOTE'
set -euo pipefail

api_base="http://127.0.0.1:${PORT}"
since="$(date '+%Y-%m-%d %H:%M:%S')"
export TMPDIR="$TMP_DIR"

mkdir -p "$TMPDIR"

if [ -n "$CAMERAS" ]; then
  # shellcheck disable=SC2206
  cameras=($CAMERAS)
elif [ -f "$CONFIG_PATH" ] && command -v jq >/dev/null 2>&1; then
  mapfile -t cameras < <(jq -r '.cameras[]?.name' "$CONFIG_PATH" | sort)
else
  mapfile -t cameras < <(
    find "$DVR_ROOT/segments" -mindepth 1 -maxdepth 1 -type d ! -name "_ingest" -printf '%f\n' 2>/dev/null | sort
  )
fi

if [ "${#cameras[@]}" -eq 0 ]; then
  echo "no_cameras_found"
  exit 1
fi

tmp_before="$(mktemp)"
tmp_streams="$(mktemp)"
trap 'rm -f "$tmp_before" "$tmp_streams"' EXIT

count_files() {
  local dir="$1"
  local pattern="$2"
  shift 2

  if [ -d "$dir" ]; then
    find "$dir" "$@" -type f -name "$pattern" 2>/dev/null | wc -l
  else
    echo 0
  fi
}

configured_producer_from_config() {
  local camera="$1"

  if [ -f "$CONFIG_PATH" ] && command -v jq >/dev/null 2>&1; then
    jq -r --arg camera "$camera" '
      .cameras[]? | select(.name == $camera) | (.ingestProducer // "inherit")
    ' "$CONFIG_PATH"
  else
    echo "unknown"
  fi
}

effective_producer_from_config() {
  local camera="$1"

  if [ -f "$CONFIG_PATH" ] && command -v jq >/dev/null 2>&1; then
    jq -r --arg camera "$camera" '
      (.ingestProducer // "membrane") as $global |
      .cameras[]? | select(.name == $camera) |
      (.ingestProducer // $global) as $configured |
      (.source // .rtsp // "") as $source |
      if $configured == "ffmpeg" then
        "ffmpeg"
      elif ($source | test("^rtsps?://"; "i")) or
           (($source | test("^https?://"; "i")) and ($source | split("?")[0] | test("\\.ts$"; "i"))) then
        "membrane"
      else
        "ffmpeg"
      end
    ' "$CONFIG_PATH"
  else
    echo "unknown"
  fi
}

for camera in "${cameras[@]}"; do
  fmp4=$(count_files "$DVR_ROOT/segments/$camera" "*.fmp4")
  m4s=$(count_files "$DVR_ROOT/segments/$camera" "*.m4s")
  printf '%s %s %s\n' "$camera" "$fmp4" "$m4s" >>"$tmp_before"
done

sleep "$WAIT_SECONDS"

service_state="$(systemctl is-active "$SERVICE" || true)"
echo "service=$service_state"

curl -fsS --max-time 5 "$api_base/api/streams" >"$tmp_streams" 2>/dev/null || true

failures=0

for camera in "${cameras[@]}"; do
  before_fmp4=$(awk -v camera="$camera" '$1 == camera {print $2}' "$tmp_before")
  before_m4s=$(awk -v camera="$camera" '$1 == camera {print $3}' "$tmp_before")
  after_fmp4=$(count_files "$DVR_ROOT/segments/$camera" "*.fmp4")
  after_m4s=$(count_files "$DVR_ROOT/segments/$camera" "*.m4s")
  recent_fmp4=$(count_files "$DVR_ROOT/segments/$camera" "*.fmp4" -mmin -3)
  recent_m4s=$(count_files "$DVR_ROOT/segments/$camera" "*.m4s" -mmin -3)
  ingest_m4s=$(count_files "$DVR_ROOT/segments/_ingest/$camera" "*.m4s")

  playlist="$(curl -fsS --max-time 5 "$api_base/$camera/live.m3u8" 2>/dev/null || true)"
  live_fmp4=$(printf "%s" "$playlist" | grep -c "\.fmp4" || true)
  live_m4s=$(printf "%s" "$playlist" | grep -c "\.m4s" || true)
  preview=$(curl -sS -o /dev/null -w "%{http_code}" --max-time 8 "$api_base/$camera/preview.mp4" 2>/dev/null || true)

  producer="unknown"
  configured="unknown"
  running="unknown"
  srs_publish="n/a"
  srs_video="n/a"
  if [ -s "$tmp_streams" ] && command -v jq >/dev/null 2>&1; then
    producer="$(jq -r --arg camera "$camera" '.streams[]? | select(.name == $camera) | (.effectiveIngestProducer // "unknown")' "$tmp_streams")"
    configured="$(jq -r --arg camera "$camera" '.streams[]? | select(.name == $camera) | (.ingestProducer // "inherit")' "$tmp_streams")"
    running="$(jq -r --arg camera "$camera" '.streams[]? | select(.name == $camera) | (.running // false | tostring)' "$tmp_streams")"
    srs_publish="$(jq -r --arg camera "$camera" '.streams[]? | select(.name == $camera) | if (.rtmpPushUrl // "") == "" then "none" else (.srs.publishActive // false | tostring) end' "$tmp_streams")"
    srs_video="$(jq -r --arg camera "$camera" '.streams[]? | select(.name == $camera) | (.srs.video.codec // "none")' "$tmp_streams")"
  else
    producer="$(effective_producer_from_config "$camera")"
    configured="$(configured_producer_from_config "$camera")"
  fi

  fmp4_delta=$((after_fmp4 - before_fmp4))
  m4s_delta=$((after_m4s - before_m4s))
  live_segments=$((live_fmp4 + live_m4s))

  printf '%s producer=%s configured=%s running=%s srs_publish=%s srs_video=%s fmp4=%s delta=%s m4s=%s delta=%s recent_fmp4=%s recent_m4s=%s ingest_m4s=%s live_segments=%s preview=%s\n' \
    "$camera" "$producer" "$configured" "$running" "$srs_publish" "$srs_video" "$after_fmp4" "$fmp4_delta" \
    "$after_m4s" "$m4s_delta" "$recent_fmp4" "$recent_m4s" "$ingest_m4s" "$live_segments" "$preview"

  if [ "$preview" != "200" ] && [ "$preview" != "206" ]; then
    failures=$((failures + 1))
  fi
  if [ "$live_segments" -le 0 ]; then
    failures=$((failures + 1))
  fi
  if [ "$recent_fmp4" -le 0 ] && [ "$recent_m4s" -le 0 ] && [ "$fmp4_delta" -le 0 ] && [ "$m4s_delta" -le 0 ]; then
    failures=$((failures + 1))
  fi
  true
done

echo "recent_producers"
if sudo -n true 2>/dev/null; then
  sudo -n journalctl -u "$SERVICE" --since "$since" --no-pager |
    grep -E "Starting (membrane|ffmpeg) for|Membrane ((RTSP|HTTP MPEG-TS) pipeline started|media stream is playable|RTMP publish enabled|RTMP publish skipped|DVR segment write failed|found no supported|(RTSP|HTTP MPEG-TS) pipeline start failed|(RTSP|HTTP MPEG-TS) pipeline exited|received video segment before init)" |
    tail -n 50 || true

  debug_lines=$(
    sudo -n journalctl -u "$SERVICE" --since "$since" --no-pager |
      grep -c "\[debug\]" || true
  )
  error_like_lines=$(
    sudo -n journalctl -u "$SERVICE" --since "$since" --no-pager |
      grep -Eiv "Args:|\[debug\]" |
      grep -Eic "\[error\]|exception|crash|DVR segment write failed|no supported (RTSP|HTTP MPEG-TS) tracks" || true
  )
else
  echo "journal_skipped=sudo_unavailable"
  debug_lines=0
  error_like_lines=0
fi

echo "debug_lines=$debug_lines"
echo "error_like_lines=$error_like_lines"

if [ "$service_state" != "active" ]; then
  failures=$((failures + 1))
fi
if [ "$error_like_lines" -gt 0 ]; then
  failures=$((failures + 1))
fi

echo "failures=$failures"
test "$failures" -eq 0
REMOTE
