#!/usr/bin/env bash
set -euo pipefail

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin${PATH:+:$PATH}"

SCRIPT_NAME="$(basename "$0")"

INSTALL_DIR="/opt/sesame-dvr"
STATE_DIR="/var/lib/sesame-dvr"
CONFIG_PATH=""
TMP_DIR="/var/dvr/tmp"
SERVICE_USER="sesame-dvr"
OUTPUT_FORMAT="summary"
COMMAND=""

usage() {
  cat <<USAGE
Usage:
  $SCRIPT_NAME smoke [options]

Support helper for protected Sesame DVR storage checks. It does not require
source, Mix, or Cargo on the server.

Commands:
  smoke                 Run read-only storage/catalog/camera health checks.

Options:
  --json                Print full JSON output.
  --install-dir PATH    Default: /opt/sesame-dvr.
  --state-dir PATH      Default: /var/lib/sesame-dvr.
  --config-path PATH    Default: <state-dir>/config.json.
  --tmp-dir PATH        Default: /var/dvr/tmp.
  --user NAME           Service user for release eval. Default: sesame-dvr.
  -h, --help            Show this help.
USAGE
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
    smoke)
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
    if [[ "$(id -u)" == "0" ]] && id -u "$SERVICE_USER" >/dev/null 2>&1; then
      install -d -o "$SERVICE_USER" -g "$(id -gn "$SERVICE_USER")" -m 0755 "$TMP_DIR"
    else
      install -d -m 0755 "$TMP_DIR"
    fi
  fi
  (
    cd "$INSTALL_DIR"
    as_service_user env \
      SESAME_DVR_LICENSE_REQUIRED=false \
      SESAME_DVR_CONFIG_PATH="$CONFIG_PATH" \
      SESAME_DVR_STATE_DIR="$STATE_DIR" \
      TMPDIR="$TMP_DIR" \
      RELEASE_TMP="$TMP_DIR/sesame-dvr-release-tmp-storage-helper-$$" \
      ERL_CRASH_DUMP=/dev/null \
      ERL_AFLAGS="+sbwt none +sbwtdcpu none +sbwtdio none" \
      "$release" eval "$code"
  )
}

smoke_code() {
  cat <<'ELIXIR'
config_path = System.fetch_env!("SESAME_DVR_CONFIG_PATH")

result =
  with {:ok, config} <- SesameDvr.Config.Loader.load(config_path),
       {:ok, report} <- SesameDvr.Storage.Migration.run(config, :smoke, []) do
    report
  else
    {:error, reason} ->
      %{
        command: :smoke,
        dryRun: true,
        status: "error",
        reason: inspect(reason),
        configPath: config_path,
        startedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
        completedAt: DateTime.utc_now() |> DateTime.to_iso8601()
      }

    other ->
      %{
        command: :smoke,
        dryRun: true,
        status: "error",
        reason: inspect(other),
        configPath: config_path,
        startedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
        completedAt: DateTime.utc_now() |> DateTime.to_iso8601()
      }
  end

IO.write(Jason.encode!(result, pretty: true) <> "\n")

if Map.get(result, :status) == "error" do
  System.halt(1)
end
ELIXIR
}

print_smoke_summary() {
  local path="$1"
  python3 - "$path" <<'PY'
import json
import sys
from pathlib import Path

doc = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
summary = doc.get("summary") or {}
readiness = doc.get("productionReadiness") or {}

def emit(key, value):
    if value not in (None, "", [], {}):
        print(f"{key}={value}")

emit("status", doc.get("status"))
emit("mode", doc.get("mode"))
emit("volumes", summary.get("volumes"))
emit("online_volumes", summary.get("onlineVolumes"))
emit("writable_volumes", summary.get("writableVolumes"))
emit("audited_volumes", summary.get("auditedVolumes"))
emit("skipped_volumes", summary.get("skippedVolumes"))
emit("audit_errors", summary.get("auditErrors"))
emit("cameras", summary.get("cameras"))
emit("cameras_with_archive", summary.get("camerasWithArchive"))
emit("cameras_without_archive", summary.get("camerasWithoutArchive"))
emit("cameras_with_gaps", summary.get("camerasWithGaps"))
emit("stale_catalog_cameras", summary.get("staleCatalogCameras"))
emit("missing_latest_files", summary.get("missingLatestFiles"))
emit("segments", summary.get("segments"))
emit("production_ready", readiness.get("ready"))
emit("production_reasons", ",".join(readiness.get("reasons") or []))
emit("distinct_filesystems", readiness.get("distinctFilesystems"))
emit("exact_mountpoint_volumes", readiness.get("exactMountpointVolumes"))

for group in readiness.get("sharedFilesystemGroups") or []:
    filesystem = group.get("filesystem")
    volume_ids = ",".join(group.get("volumeIds") or [])
    if filesystem and volume_ids:
        print(f"shared_filesystem={filesystem} volumes={volume_ids}")

for camera in doc.get("cameras") or []:
    status = camera.get("status")
    if status and status not in {"ok", "disabled"}:
        name = camera.get("name") or "<unknown>"
        bits = [f"camera={name}", f"status={status}"]
        if camera.get("latestPath"):
            bits.append(f"latest={camera.get('latestPath')}")
        if camera.get("gapCount"):
            bits.append(f"gaps={camera.get('gapCount')}")
        print(" ".join(bits))

if doc.get("reason"):
    emit("reason", doc.get("reason"))
PY
}

run_smoke() {
  local output rc
  output="$(mktemp "${TMPDIR:-/tmp}/sesame-dvr-storage-smoke.XXXXXX")"

  set +e
  release_eval "$(smoke_code)" > "$output"
  rc=$?
  set -e

  if [[ "$OUTPUT_FORMAT" == "json" ]]; then
    cat "$output"
  else
    print_smoke_summary "$output"
  fi
  rm -f "$output"
  return "$rc"
}

main() {
  INSTALL_DIR="$(abs_path "$INSTALL_DIR")"
  STATE_DIR="$(abs_path "$STATE_DIR")"
  TMP_DIR="$(abs_path "$TMP_DIR")"
  if [[ -z "$CONFIG_PATH" ]]; then
    CONFIG_PATH="$STATE_DIR/config.json"
  fi
  CONFIG_PATH="$(abs_path "$CONFIG_PATH")"

  case "$COMMAND" in
    smoke)
      need_cmd python3
      run_smoke
      ;;
    *)
      die "unknown command: $COMMAND"
      ;;
  esac
}

main "$@"
