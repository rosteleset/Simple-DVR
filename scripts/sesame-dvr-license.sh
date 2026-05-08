#!/usr/bin/env bash
set -euo pipefail

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin${PATH:+:$PATH}"

SCRIPT_NAME="$(basename "$0")"

INSTALL_DIR="/opt/sesame-dvr"
STATE_DIR="/var/lib/sesame-dvr"
CONFIG_PATH=""
ENV_FILE=""
TMP_DIR="/var/dvr/tmp"
SERVICE_USER="sesame-dvr"
PORT="${PORT:-3000}"
OUTPUT_FORMAT="summary"
PREFER_API=1
COMMAND=""

usage() {
  cat <<USAGE
Usage:
  $SCRIPT_NAME status [options]
  $SCRIPT_NAME renew [options]
  $SCRIPT_NAME fingerprint [options]

Support helper for protected Sesame DVR installs. It does not require source,
Mix, or Cargo on the server.

Commands:
  status                 Show current license status.
  renew                  Renew online license lease now.
  fingerprint            Print host fingerprint snapshot.

Options:
  --json                 Print JSON output.
  --raw                  With fingerprint: print only the fingerprint value.
  --api-only             Do not fall back to release eval.
  --release-only         Do not use local runtime API.
  --install-dir PATH     Default: /opt/sesame-dvr.
  --state-dir PATH       Default: /var/lib/sesame-dvr.
  --config-path PATH     Default: <state-dir>/config.json.
  --env-file PATH        Default: <state-dir>/sesame-dvr.env.
  --tmp-dir PATH         Default: /var/dvr/tmp.
  --user NAME            Service user for release eval. Default: sesame-dvr.
  --port PORT            Local runtime HTTP port. Default: $PORT.
  -h, --help             Show this help.
USAGE
}

log() {
  printf '[%s] %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$*" >&2
}

warn() {
  printf '[%s] warning: %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$*" >&2
}

die() {
  printf '%s: %s\n' "$SCRIPT_NAME" "$*" >&2
  exit 1
}

require_arg() {
  local name="$1"
  local value="${2:-}"
  if [[ -z "$value" ]]; then
    die "$name requires a value"
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    status|renew|fingerprint)
      if [[ -n "$COMMAND" ]]; then
        die "only one command can be passed"
      fi
      COMMAND="$1"
      shift
      ;;
    --json)
      OUTPUT_FORMAT="json"
      shift
      ;;
    --raw)
      OUTPUT_FORMAT="raw"
      shift
      ;;
    --api-only)
      PREFER_API=2
      shift
      ;;
    --release-only)
      PREFER_API=0
      shift
      ;;
    --install-dir)
      require_arg "$1" "${2:-}"
      INSTALL_DIR="$2"
      shift 2
      ;;
    --state-dir)
      require_arg "$1" "${2:-}"
      STATE_DIR="$2"
      shift 2
      ;;
    --config-path)
      require_arg "$1" "${2:-}"
      CONFIG_PATH="$2"
      shift 2
      ;;
    --env-file)
      require_arg "$1" "${2:-}"
      ENV_FILE="$2"
      shift 2
      ;;
    --tmp-dir)
      require_arg "$1" "${2:-}"
      TMP_DIR="$2"
      shift 2
      ;;
    --user)
      require_arg "$1" "${2:-}"
      SERVICE_USER="$2"
      shift 2
      ;;
    --port)
      require_arg "$1" "${2:-}"
      PORT="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      usage >&2
      die "unknown argument: $1"
      ;;
  esac
done

if [[ -z "$COMMAND" ]]; then
  usage >&2
  die "command is required"
fi

abs_path() {
  local path="$1"
  if [[ "$path" = /* ]]; then
    printf '%s\n' "$path"
  else
    printf '%s/%s\n' "$(pwd)" "$path"
  fi
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

read_token_from_env_file() {
  local file="${1:-}"
  [[ -n "$file" && -f "$file" ]] || return 0
  (
    set -a
    # shellcheck source=/dev/null
    . "$file" >/dev/null 2>&1 || exit 0
    printf '%s' "${SESAME_DVR_MANAGEMENT_TOKEN:-}"
  )
}

api_request() {
  local method="$1"
  local path="$2"
  local output="$3"
  local token="${SESAME_DVR_MANAGEMENT_TOKEN:-}"
  local curl_args=(-sS -o "$output" -w '%{http_code}' --max-time 15 -X "$method")

  if [[ -z "$token" ]]; then
    token="$(read_token_from_env_file "$ENV_FILE")"
  fi
  if [[ -n "$token" ]]; then
    curl_args+=(-H "X-Management-Token: $token" -H "Authorization: Bearer $token")
  fi
  curl_args+=("http://127.0.0.1:$PORT$path")

  local code rc
  set +e
  code="$(curl "${curl_args[@]}" 2>/dev/null)"
  rc=$?
  set -e

  if [[ "$rc" -ne 0 || -z "$code" || "$code" == "000" ]]; then
    return 1
  fi
  if [[ "$code" != 2* ]]; then
    warn "runtime API returned HTTP $code"
    return 1
  fi
  return 0
}

as_service_user() {
  if [[ "$(id -u)" == "0" ]] && id -u "$SERVICE_USER" >/dev/null 2>&1; then
    if command -v runuser >/dev/null 2>&1; then
      runuser -u "$SERVICE_USER" -- "$@"
      return $?
    fi
  fi

  "$@"
}

release_eval() {
  local code="$1"
  local release="$INSTALL_DIR/bin/sesame_dvr"
  [[ -x "$release" ]] || die "release is missing or not executable: $release"

  if [[ ! -d "$TMP_DIR" ]]; then
    install -d -m 0755 "$TMP_DIR"
  fi
  (
    cd "$INSTALL_DIR"
    as_service_user env \
      SESAME_DVR_LICENSE_REQUIRED=false \
      SESAME_DVR_CONFIG_PATH="$CONFIG_PATH" \
      SESAME_DVR_STATE_DIR="$STATE_DIR" \
      SESAME_DVR_LICENSE_PATH="$STATE_DIR/license.json" \
      TMPDIR="$TMP_DIR" \
      RELEASE_TMP="$TMP_DIR/sesame-dvr-release-tmp-license-helper-$$" \
      ERL_CRASH_DUMP=/dev/null \
      ERL_AFLAGS="+sbwt none +sbwtdcpu none +sbwtdio none" \
      "$release" eval "$code"
  )
}

status_code() {
  cat <<'ELIXIR'
status = SesameDvr.LicenseGuard.status()
IO.write(Jason.encode!(%{"license" => status}, pretty: true) <> "\n")
ELIXIR
}

renew_code() {
  cat <<'ELIXIR'
renewal =
  case SesameDvr.LicenseGuard.renew_lease() do
    {:ok, state} -> %{"status" => "ok", "state" => state}
    {:error, reason} -> %{"status" => "error", "reason" => inspect(reason)}
    %{} = status -> %{"status" => "ok", "state" => status}
    other -> %{"status" => "unknown", "result" => inspect(other)}
  end

IO.write(Jason.encode!(%{
  "renewal" => renewal,
  "license" => SesameDvr.LicenseGuard.status()
}, pretty: true) <> "\n")
ELIXIR
}

fingerprint_code() {
  if [[ "$OUTPUT_FORMAT" == "raw" ]]; then
    cat <<'ELIXIR'
IO.write(SesameDvr.HostFingerprint.fingerprint() <> "\n")
ELIXIR
  else
    cat <<'ELIXIR'
snapshot = SesameDvr.HostFingerprint.snapshot()
IO.write(Jason.encode!(%{
  "mode" => "license-helper-fingerprint",
  "generatedAt" => DateTime.utc_now() |> DateTime.to_iso8601(),
  "fingerprint" => snapshot["fingerprint"],
  "snapshot" => snapshot
}, pretty: true) <> "\n")
ELIXIR
  fi
}

print_license_summary() {
  local path="$1"
  python3 - "$path" <<'PY'
import json
import sys
from pathlib import Path

doc = json.loads(Path(sys.argv[1]).read_text())
root = doc.get("license") or doc
license_doc = root.get("license") or {}
effective = root.get("effective") or {}
lease = root.get("lease") or {}

rows = [
    ("status", root.get("status")),
    ("valid", root.get("valid")),
    ("effective_valid", effective.get("valid")),
    ("effective_reason", effective.get("reason")),
    ("license_id", license_doc.get("licenseId")),
    ("customer_id", license_doc.get("customerId")),
    ("server_name", license_doc.get("serverName")),
    ("expires_at", license_doc.get("expiresAt")),
    ("lease_status", lease.get("status")),
    ("lease_valid_until", lease.get("validUntil")),
]

for key, value in rows:
    if value not in (None, "", [], {}):
        print(f"{key}={value}")
PY
}

print_renew_summary() {
  local path="$1"
  python3 - "$path" <<'PY'
import json
import sys
from pathlib import Path

doc = json.loads(Path(sys.argv[1]).read_text())
root = doc.get("license") or doc
renewal = doc.get("renewal") or {}

def emit(key, value):
    if value not in (None, "", [], {}):
        print(f"{key}={value}")

if isinstance(renewal, dict) and renewal:
    emit("renewal_status", renewal.get("status"))
    emit("renewal_reason", renewal.get("reason"))

if isinstance(root, dict) and "status" in root:
    emit("status", root.get("status"))
    emit("valid", root.get("valid"))
    lease = root.get("lease") or {}
    emit("lease_status", lease.get("status"))
    emit("lease_valid_until", lease.get("validUntil"))
elif isinstance(root, dict) and "ok" in root:
    emit("ok", root.get("ok"))
else:
    print(json.dumps(root, ensure_ascii=False, sort_keys=True))
PY
}

run_status() {
  local output
  output="$(mktemp "${TMPDIR:-/tmp}/sesame-dvr-license-status.XXXXXX")"
  if [[ "$PREFER_API" != "0" ]] && api_request GET "/api/system/license" "$output"; then
    :
  elif [[ "$PREFER_API" == "2" ]]; then
    die "runtime API is unavailable"
  else
    release_eval "$(status_code)" > "$output"
  fi

  if [[ "$OUTPUT_FORMAT" == "json" ]]; then
    cat "$output"
  else
    print_license_summary "$output"
  fi
  rm -f "$output"
}

run_renew() {
  local output
  output="$(mktemp "${TMPDIR:-/tmp}/sesame-dvr-license-renew.XXXXXX")"
  if [[ "$PREFER_API" != "0" ]] && api_request POST "/api/system/license/renew" "$output"; then
    :
  elif [[ "$PREFER_API" == "2" ]]; then
    die "runtime API is unavailable"
  else
    release_eval "$(renew_code)" > "$output"
  fi

  if [[ "$OUTPUT_FORMAT" == "json" ]]; then
    cat "$output"
  else
    print_renew_summary "$output"
  fi
  rm -f "$output"
}

run_fingerprint() {
  release_eval "$(fingerprint_code)"
}

main() {
  INSTALL_DIR="$(abs_path "$INSTALL_DIR")"
  STATE_DIR="$(abs_path "$STATE_DIR")"
  TMP_DIR="$(abs_path "$TMP_DIR")"
  if [[ -z "$CONFIG_PATH" ]]; then
    CONFIG_PATH="$STATE_DIR/config.json"
  fi
  if [[ -z "$ENV_FILE" ]]; then
    ENV_FILE="$STATE_DIR/sesame-dvr.env"
  fi
  CONFIG_PATH="$(abs_path "$CONFIG_PATH")"
  ENV_FILE="$(abs_path "$ENV_FILE")"

  case "$COMMAND" in
    status)
      need_cmd python3
      run_status
      ;;
    renew)
      need_cmd python3
      run_renew
      ;;
    fingerprint)
      run_fingerprint
      ;;
    *)
      die "unknown command: $COMMAND"
      ;;
  esac
}

main "$@"
