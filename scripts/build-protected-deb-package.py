#!/usr/bin/env python3
"""Build a Debian package from a protected SesameDVR release artifact."""

from __future__ import annotations

import argparse
import copy
import hashlib
import io
import json
import os
import re
import stat
import tarfile
from pathlib import Path, PurePosixPath
from typing import Iterable


DEFAULT_INSTALL_DIR = "/opt/sesame-dvr"
DEFAULT_STATE_DIR = "/var/lib/sesame-dvr"
DEFAULT_TMP_DIR = "/var/dvr/tmp"
PACKAGE_NAME = "sesame-dvr-protected"


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--artifact-dir", required=True, help="Directory with artifact.json and release tar.gz")
    parser.add_argument("--out", required=True, help="Output .deb path")
    parser.add_argument("--package-version", help="Package version suffix/build id")
    parser.add_argument("--target-label", help="Target label used in package description")
    parser.add_argument("--license-server-url", default="https://license.sesameware.com/sesame-dvr-license")
    parser.add_argument("--updater", help="Path to sesame-dvr-update script")
    parser.add_argument("--repair-helper", help="Path to sesame-dvr-repair script")
    parser.add_argument("--license-helper", help="Path to sesame-dvr-license script")
    parser.add_argument("--support-diagnostics", help="Path to sesame-dvr-support-diagnostics script")
    parser.add_argument("--storage-helper", help="Path to sesame-dvr-storage script")
    parser.add_argument("--storage-garbage-cleaner", help="Path to sesame-dvr-clean-storage-garbage script")
    parser.add_argument("--offline-installer", help="Path to sesame-dvr-offline-install script")
    parser.add_argument("--maintainer", default="SesameWare <support@sesameware.com>")
    return parser.parse_args()


def fail(message: str) -> None:
    raise SystemExit(message)


def read_json(path: Path) -> dict:
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except Exception as exc:
        fail(f"invalid JSON {path}: {exc}")
    if not isinstance(value, dict):
        fail(f"{path} must contain a JSON object")
    return value


def safe_relative_path(value: str, label: str) -> PurePosixPath:
    if not isinstance(value, str) or not value.strip():
        fail(f"{label} is missing")
    path = PurePosixPath(value)
    if path.is_absolute() or ".." in path.parts or str(path) in {"", "."}:
        fail(f"{label} is unsafe: {value}")
    return path


def sanitize_slug(value: object, fallback: str = "unknown") -> str:
    slug = re.sub(r"[^A-Za-z0-9.+~]+", ".", str(value or "").strip())
    slug = slug.strip(".")
    return slug or fallback


def debian_version(build_id: str | None) -> str:
    slug = sanitize_slug(build_id, "local").lower()
    if slug[0].isdigit():
        return slug
    return f"0.1.0+{slug}"


def debian_arch(value: object) -> str:
    arch = str(value or "").strip()
    aliases = {
        "x86_64": "amd64",
        "amd64": "amd64",
    }
    normalized = aliases.get(arch, arch or "amd64")
    if normalized != "amd64":
        fail(f"unsupported Debian package architecture {arch!r}; only amd64 is supported")
    return normalized


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def tarinfo(name: str, mode: int, size: int = 0, type_: bytes = tarfile.REGTYPE) -> tarfile.TarInfo:
    info = tarfile.TarInfo(name)
    info.mode = mode
    info.uid = 0
    info.gid = 0
    info.uname = "root"
    info.gname = "root"
    info.mtime = 0
    info.size = size
    info.type = type_
    return info


def add_bytes(tar: tarfile.TarFile, name: str, data: str | bytes, mode: int = 0o644) -> None:
    raw = data.encode("utf-8") if isinstance(data, str) else data
    info = tarinfo(name, mode, len(raw))
    tar.addfile(info, io.BytesIO(raw))


def add_dir(tar: tarfile.TarFile, name: str, mode: int = 0o755) -> None:
    normalized = name.rstrip("/")
    if not normalized:
        return
    info = tarinfo(normalized, mode, 0, tarfile.DIRTYPE)
    tar.addfile(info)


def add_parent_dirs(tar: tarfile.TarFile, name: str, seen: set[str]) -> None:
    path = PurePosixPath(name)
    parts = path.parts[:-1]
    current = ""
    for part in parts:
        if part == ".":
            current = "."
            continue
        current = f"{current}/{part}" if current else part
        normalized = current.rstrip("/")
        if normalized and normalized not in seen:
            seen.add(normalized)
            add_dir(tar, normalized)


def add_file_with_parents(
    tar: tarfile.TarFile,
    name: str,
    data: str | bytes,
    seen_dirs: set[str],
    mode: int = 0o644,
) -> None:
    add_parent_dirs(tar, name, seen_dirs)
    add_bytes(tar, name, data, mode)


def service_unit(role: str, description: str, port: str = "3000") -> str:
    runtime_url = ""
    onvif_port_line = ""
    port_line = f"Environment=PORT={port}"
    release_node = "sesame_dvr"
    release_tmp = f"{DEFAULT_TMP_DIR}/sesame-dvr-release-tmp"
    if role == "dvr":
        runtime_url = "Environment=SESAME_DVR_ONVIF_RUNTIME_URL=http://127.0.0.1:3001"
    if role == "onvif":
        port_line = "# PORT is unused by the ONVIF-only runtime"
        onvif_port_line = "Environment=SESAME_DVR_ONVIF_PORT=3001"
        release_node = "sesame_dvr_onvif"
        release_tmp = f"{DEFAULT_TMP_DIR}/sesame-dvr-release-tmp-onvif"

    return f"""[Unit]
Description={description}
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=sesame-dvr
Group=sesame-dvr
WorkingDirectory={DEFAULT_INSTALL_DIR}
Environment=PATH=/usr/local/bin:/usr/bin:/bin
{port_line}
Environment=TMPDIR={DEFAULT_TMP_DIR}
Environment=RELEASE_NODE={release_node}
Environment=RELEASE_TMP={release_tmp}
Environment=SESAME_DVR_ROLE={role}
{runtime_url}
{onvif_port_line}
Environment=SESAME_DVR_CONFIG_PATH={DEFAULT_STATE_DIR}/config.json
Environment=SESAME_DVR_STATE_DIR={DEFAULT_STATE_DIR}
Environment=SESAME_DVR_LICENSE_REQUIRED=true
Environment=SESAME_DVR_PROTECTED_RUNTIME=true
Environment=SESAME_DVR_VERSION_INFO_REQUIRED=true
Environment=SESAME_DVR_LICENSE_PATH={DEFAULT_STATE_DIR}/license.json
Environment=SESAME_DVR_UPDATE_UNIT=sesame-dvr-update.service
Environment=SESAME_DVR_ROLLBACK_UNIT=sesame-dvr-rollback.service
Environment=SESAME_DVR_UPDATE_STATUS_PATH={DEFAULT_STATE_DIR}/update/status.json
Environment=SESAME_DVR_UPDATE_LOG_PATH={DEFAULT_STATE_DIR}/update/update.log
Environment=ERL_CRASH_DUMP={DEFAULT_STATE_DIR}/crash/erl_crash.dump
Environment=ERL_CRASH_DUMP_SECONDS=30
Environment="ERL_AFLAGS=+sbwt none +sbwtdcpu none +sbwtdio none"
Environment=RUST_BACKTRACE=full
Environment=MALLOC_ARENA_MAX=64
EnvironmentFile=-/etc/default/sesame-dvr
EnvironmentFile=-{DEFAULT_STATE_DIR}/sesame-dvr.env
ExecStart={DEFAULT_INSTALL_DIR}/bin/sesame_dvr start
ExecStop={DEFAULT_INSTALL_DIR}/bin/sesame_dvr stop
Restart=always
RestartSec=3
TimeoutStopSec=30
KillSignal=SIGTERM
SuccessExitStatus=143
LimitNOFILE=65535
LimitCORE=infinity

[Install]
WantedBy=multi-user.target
"""


def update_service_unit(action: str = "update") -> str:
    if action == "rollback":
        description = "Sesame DVR Rollback"
        action_env = (
            "Environment=SESAME_DVR_UPDATE_ACTION=rollback\n"
            f"Environment=SESAME_DVR_ROLLBACK_STATE_PATH={DEFAULT_STATE_DIR}/update/rollback.json"
        )
    else:
        description = "Sesame DVR Update"
        action_env = ""

    return f"""[Unit]
Description={description}
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
User=root
Group=root
Environment=PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/bin
Environment=SESAME_DVR_STATE_DIR={DEFAULT_STATE_DIR}
Environment=SESAME_DVR_UPDATE_STATE_DIR={DEFAULT_STATE_DIR}/update
Environment=SESAME_DVR_UPDATE_STATUS_PATH={DEFAULT_STATE_DIR}/update/status.json
Environment=SESAME_DVR_UPDATE_LOG_PATH={DEFAULT_STATE_DIR}/update/update.log
{action_env}
Environment=SESAME_DVR_UPDATE_SERVICE_USER=sesame-dvr
Environment=SESAME_DVR_UPDATE_SERVICE_GROUP=sesame-dvr
Environment=SESAME_DVR_UPDATER=/usr/sbin/sesame-dvr-update
EnvironmentFile=-/etc/default/sesame-dvr
EnvironmentFile=-{DEFAULT_STATE_DIR}/sesame-dvr.env
ExecStart=/usr/sbin/sesame-dvr-update-systemd-run
Nice=5
IOSchedulingClass=best-effort
IOSchedulingPriority=6

[Install]
WantedBy=multi-user.target
"""


def update_runner() -> str:
    return """#!/usr/bin/env bash
set -euo pipefail

STATE_DIR="${SESAME_DVR_STATE_DIR:-/var/lib/sesame-dvr}"
UPDATE_STATE_DIR="${SESAME_DVR_UPDATE_STATE_DIR:-$STATE_DIR/update}"
UPDATE_STATUS_PATH="${SESAME_DVR_UPDATE_STATUS_PATH:-$UPDATE_STATE_DIR/status.json}"
UPDATE_LOG_PATH="${SESAME_DVR_UPDATE_LOG_PATH:-$UPDATE_STATE_DIR/update.log}"
SERVICE_USER="${SESAME_DVR_UPDATE_SERVICE_USER:-sesame-dvr}"
SERVICE_GROUP="${SESAME_DVR_UPDATE_SERVICE_GROUP:-sesame-dvr}"
UPDATER="${SESAME_DVR_UPDATER:-/usr/sbin/sesame-dvr-update}"
ACTION="${SESAME_DVR_UPDATE_ACTION:-update}"

timestamp() {
  date -u '+%Y-%m-%dT%H:%M:%SZ'
}

prepare_state_dir() {
  install -d -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0750 "$UPDATE_STATE_DIR"
  if [ ! -e "$UPDATE_LOG_PATH" ]; then
    install -m 0640 -o "$SERVICE_USER" -g "$SERVICE_GROUP" /dev/null "$UPDATE_LOG_PATH"
  fi
}

write_status() {
  local status="$1"
  local exit_code="${2:-}"
  local now
  now="$(timestamp)"
  python3 - "$UPDATE_STATUS_PATH" "$status" "$exit_code" "$now" "$UPDATE_LOG_PATH" <<'PY'
import json
import os
import sys
from pathlib import Path

path = Path(sys.argv[1])
status = sys.argv[2]
exit_code_raw = sys.argv[3]
now = sys.argv[4]
log_path = sys.argv[5]

try:
    current = json.loads(path.read_text())
    if not isinstance(current, dict):
        current = {}
except Exception:
    current = {}

doc = dict(current)
doc["status"] = status
doc["updatedAt"] = now
doc["pid"] = os.getpid()
doc["logPath"] = log_path
if status == "running":
    doc["startedAt"] = now
    doc["finishedAt"] = None
    doc["exitCode"] = None
else:
    doc["startedAt"] = current.get("startedAt") or now
    doc["finishedAt"] = now
    try:
        doc["exitCode"] = int(exit_code_raw)
    except Exception:
        doc["exitCode"] = None

path.parent.mkdir(parents=True, exist_ok=True)
path.write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\\n")
PY
  chown "$SERVICE_USER:$SERVICE_GROUP" "$UPDATE_STATUS_PATH" 2>/dev/null || true
  chmod 0640 "$UPDATE_STATUS_PATH" 2>/dev/null || true
}

truthy() {
  case "${1:-}" in
    1|true|TRUE|yes|YES|on|ON) return 0 ;;
    *) return 1 ;;
  esac
}

main() {
  prepare_state_dir
  write_status running
  if [ ! -x "$UPDATER" ]; then
    printf '[%s] updater is missing or not executable: %s\\n' "$(timestamp)" "$UPDATER" >> "$UPDATE_LOG_PATH"
    write_status failed 127
    exit 127
  fi

  args=()
  if [ "$ACTION" = "rollback" ]; then
    args+=(--rollback-previous)
  elif [ "$ACTION" != "update" ]; then
    printf '[%s] unsupported update action: %s\\n' "$(timestamp)" "$ACTION" >> "$UPDATE_LOG_PATH"
    write_status failed 64
    exit 64
  fi

  if truthy "${SESAME_DVR_UPDATE_SKIP_SMOKE:-0}"; then
    args+=(--skip-smoke)
  fi

  set +e
  {
    printf '\\n[%s] starting Sesame DVR %s\\n' "$(timestamp)" "$ACTION"
    if [ "${#args[@]}" -gt 0 ]; then
      "$UPDATER" "${args[@]}"
    else
      "$UPDATER"
    fi
    rc=$?
    printf '[%s] Sesame DVR %s exited rc=%s\\n' "$(timestamp)" "$ACTION" "$rc"
  } >> "$UPDATE_LOG_PATH" 2>&1
  set -e
  if [ "$rc" = "0" ]; then
    write_status success "$rc"
  else
    write_status failed "$rc"
  fi
  exit "$rc"
}

main "$@"
"""


def default_env(license_server_url: str) -> str:
    return f"""# Sesame DVR protected package defaults.
# Runtime-specific secrets may also be placed in {DEFAULT_STATE_DIR}/sesame-dvr.env.
PORT=3000
SESAME_DVR_LICENSE_SERVER_URL={license_server_url}
SESAME_DVR_RETENTION_STARTUP_EXPIRED_HOUR_SCAN_ENABLED=0
# SESAME_DVR_MANAGEMENT_TOKEN=
"""


def tmpfiles_conf() -> str:
    return f"""d {DEFAULT_STATE_DIR} 0750 sesame-dvr sesame-dvr -
d {DEFAULT_STATE_DIR}/crash 0750 sesame-dvr sesame-dvr -
d {DEFAULT_STATE_DIR}/update 0750 sesame-dvr sesame-dvr -
d /var/dvr 0755 sesame-dvr sesame-dvr -
d {DEFAULT_TMP_DIR} 0750 sesame-dvr sesame-dvr -
"""


def needrestart_conf() -> str:
    return """# SesameDVR must be restarted only by the controlled updater/drain path.
# unattended-upgrades/needrestart may update libraries such as systemd/nginx,
# but must not restart the DVR service behind the updater.
$nrconf{override_rc}{qr(^sesame-dvr\\.service$)} = 0;
$nrconf{override_rc}{qr(^sesame-dvr$)} = 0;
"""


def coredump_conf() -> str:
    return """# Keep native/BEAM abort diagnostics available without allowing unbounded
# coredump growth on DVR hosts. SesameDVR can legitimately reach tens of GB RSS
# under full ingest load; too-small ProcessSizeMax/ExternalSizeMax makes
# systemd-coredump record only metadata, leaving coredumpctl without a core.
[Coredump]
Storage=external
Compress=yes
ProcessSizeMax=64G
ExternalSizeMax=64G
MaxUse=48G
KeepFree=64G
"""


def disable_apport_script() -> str:
    return """install -d -m 0755 /etc/default
if [ -f /etc/default/apport ] && [ ! -f /etc/default/apport.sesame-dvr.bak ]; then
  cp -a /etc/default/apport /etc/default/apport.sesame-dvr.bak || true
fi
cat > /etc/default/apport <<'CONF'
# SesameDVR uses ERL_CRASH_DUMP/native logs plus systemd-coredump best-effort.
# Do not let apport attach as a second coredump consumer on production DVR hosts.
enabled=0
CONF
chmod 0644 /etc/default/apport
if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
  systemctl disable --now apport.service >/dev/null 2>&1 || true
fi
"""


def postinst() -> str:
    return f"""#!/bin/sh
set -e

if ! getent group sesame-dvr >/dev/null 2>&1; then
  if command -v addgroup >/dev/null 2>&1; then
    addgroup --system sesame-dvr
  else
    groupadd --system sesame-dvr
  fi
fi

if ! id -u sesame-dvr >/dev/null 2>&1; then
  if command -v adduser >/dev/null 2>&1; then
    adduser --system --ingroup sesame-dvr --home {DEFAULT_STATE_DIR} --no-create-home --disabled-login --disabled-password sesame-dvr
  else
    useradd --system --gid sesame-dvr --home-dir {DEFAULT_STATE_DIR} --shell /usr/sbin/nologin sesame-dvr
  fi
fi

install -d -o sesame-dvr -g sesame-dvr -m 0750 {DEFAULT_STATE_DIR} {DEFAULT_STATE_DIR}/crash {DEFAULT_STATE_DIR}/update {DEFAULT_TMP_DIR}
install -d -o sesame-dvr -g sesame-dvr -m 0755 /var/dvr

{disable_apport_script()}

if command -v systemd-tmpfiles >/dev/null 2>&1; then
  systemd-tmpfiles --create sesame-dvr.conf || true
fi

if [ ! -x {DEFAULT_INSTALL_DIR}/bin/sesame_dvr ]; then
  echo "sesame-dvr-protected: release binary is missing" >&2
  exit 1
fi

if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
  systemctl daemon-reload || true
  systemctl enable sesame-dvr.service >/dev/null 2>&1 || true
  if [ -s {DEFAULT_STATE_DIR}/license.json ]; then
    systemctl restart sesame-dvr.service
    systemctl is-active --quiet sesame-dvr.service
  else
    echo "sesame-dvr-protected: {DEFAULT_STATE_DIR}/license.json is missing; service was not started" >&2
  fi
fi

exit 0
"""


def prerm() -> str:
    return """#!/bin/sh
set -e

if [ "$1" = "remove" ] || [ "$1" = "deconfigure" ]; then
  if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
    systemctl stop sesame-dvr.service sesame-dvr-onvif.service 2>/dev/null || true
  fi
fi

exit 0
"""


def postrm() -> str:
    return """#!/bin/sh
set -e

if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
  systemctl daemon-reload || true
fi

exit 0
"""


def sanitize_contract(contract: dict) -> dict:
    result = copy.deepcopy(contract)
    license_meta = result.get("license") if isinstance(result.get("license"), dict) else {}
    result["license"] = {
        "publicKey": license_meta.get("publicKey"),
        "schema": license_meta.get("schema"),
        "activation": "license-server",
    }
    return result


def sanitize_manifest(manifest: dict) -> dict:
    result = copy.deepcopy(manifest)
    result.pop("license", None)
    result.pop("reusedNifArtifact", None)
    builder = result.get("builder")
    if isinstance(builder, dict):
        builder.pop("cacheVolumes", None)
        native = builder.get("native")
        if isinstance(native, dict):
            native.pop("cacheVolumes", None)
            native.pop("artifact", None)
    return result


def control_file(version: str, arch: str, installed_size_kb: int, maintainer: str, target_label: str) -> str:
    return f"""Package: {PACKAGE_NAME}
Version: {version}
Section: video
Priority: optional
Architecture: {arch}
Maintainer: {maintainer}
Depends: ca-certificates, curl, ffmpeg, libc6, openssl, python3, sudo
Installed-Size: {installed_size_kb}
Homepage: https://sesameware.com/
Description: Protected Sesame DVR server
 Protected Sesame DVR release package for {target_label}.
 This package installs the prebuilt release, systemd units, tmpfiles
 configuration, default environment file, and update/support helpers.
"""


def package_scripts(args: argparse.Namespace) -> list[tuple[Path, str]]:
    mapping = [
        (args.updater, "./usr/sbin/sesame-dvr-update"),
        (args.repair_helper, "./usr/sbin/sesame-dvr-repair"),
        (args.license_helper, "./usr/sbin/sesame-dvr-license"),
        (args.support_diagnostics, "./usr/sbin/sesame-dvr-support-diagnostics"),
        (args.storage_helper, "./usr/sbin/sesame-dvr-storage"),
        (args.storage_garbage_cleaner, "./usr/sbin/sesame-dvr-clean-storage-garbage"),
        (args.offline_installer, "./usr/sbin/sesame-dvr-offline-install"),
    ]
    result: list[tuple[Path, str]] = []
    for source, dest in mapping:
        if not source:
            continue
        path = Path(source)
        if not path.is_file():
            fail(f"script not found: {path}")
        result.append((path, dest))
    return result


def add_release_tarball(tar: tarfile.TarFile, artifact_path: Path, seen_dirs: set[str]) -> int:
    total_size = 0
    with tarfile.open(artifact_path, "r:gz") as source:
        for member in source:
            source_name = PurePosixPath(member.name)
            if source_name.is_absolute() or ".." in source_name.parts:
                fail(f"unsafe release artifact member: {member.name}")
            if not source_name.parts or source_name.parts[0] != "sesame_dvr":
                continue

            rel = PurePosixPath(*source_name.parts[1:]) if len(source_name.parts) > 1 else PurePosixPath("")
            target_name = "./opt/sesame-dvr" if str(rel) in {"", "."} else f"./opt/sesame-dvr/{rel.as_posix()}"
            add_parent_dirs(tar, target_name, seen_dirs)

            info = copy.copy(member)
            info.name = target_name
            info.uid = 0
            info.gid = 0
            info.uname = "root"
            info.gname = "root"
            info.mtime = 0
            if info.isdir():
                seen_dirs.add(target_name.rstrip("/"))
                info.mode = info.mode or 0o755
                tar.addfile(info)
            elif info.isfile():
                extracted = source.extractfile(member)
                if extracted is None:
                    fail(f"cannot read release member: {member.name}")
                total_size += info.size
                tar.addfile(info, extracted)
            elif info.issym() or info.islnk():
                tar.addfile(info)
            else:
                continue
    return total_size


def build_data_tar(
    args: argparse.Namespace,
    artifact_path: Path,
    contract: dict,
    manifest: dict,
) -> tuple[bytes, int]:
    buffer = io.BytesIO()
    seen_dirs: set[str] = set()
    total_size = 0

    with tarfile.open(fileobj=buffer, mode="w:xz", format=tarfile.GNU_FORMAT) as tar:
        for directory in [
            "./opt",
            "./etc",
            "./etc/default",
            "./etc/needrestart",
            "./etc/needrestart/conf.d",
            "./etc/systemd",
            "./etc/systemd/coredump.conf.d",
            "./lib",
            "./lib/systemd",
            "./lib/systemd/system",
            "./usr",
            "./usr/lib",
            "./usr/lib/tmpfiles.d",
            "./usr/sbin",
            "./usr/share",
            "./usr/share/doc",
            f"./usr/share/doc/{PACKAGE_NAME}",
            "./var",
            "./var/lib",
            f".{DEFAULT_STATE_DIR}",
            f".{DEFAULT_STATE_DIR}/crash",
            f".{DEFAULT_STATE_DIR}/update",
            "./var/dvr",
            f".{DEFAULT_TMP_DIR}",
        ]:
            seen_dirs.add(directory)
            add_dir(tar, directory)

        total_size += add_release_tarball(tar, artifact_path, seen_dirs)

        generated_files = {
            "./etc/default/sesame-dvr": default_env(args.license_server_url),
            "./etc/needrestart/conf.d/99-sesame-dvr-no-auto-restart.conf": needrestart_conf(),
            "./etc/systemd/coredump.conf.d/50-sesame-dvr.conf": coredump_conf(),
            "./lib/systemd/system/sesame-dvr.service": service_unit("dvr", "Sesame DVR"),
            "./lib/systemd/system/sesame-dvr-onvif.service": service_unit("onvif", "Sesame DVR ONVIF runtime"),
            "./lib/systemd/system/sesame-dvr-update.service": update_service_unit(),
            "./lib/systemd/system/sesame-dvr-rollback.service": update_service_unit("rollback"),
            "./usr/lib/tmpfiles.d/sesame-dvr.conf": tmpfiles_conf(),
            f"./usr/share/doc/{PACKAGE_NAME}/artifact.json": json.dumps(
                sanitize_contract(contract), ensure_ascii=False, indent=2, sort_keys=True
            )
            + "\n",
            f"./usr/share/doc/{PACKAGE_NAME}/manifest.json": json.dumps(
                sanitize_manifest(manifest), ensure_ascii=False, indent=2, sort_keys=True
            )
            + "\n",
            f"./usr/share/doc/{PACKAGE_NAME}/README.Debian": (
                "Sesame DVR protected package.\n\n"
                f"Install a signed license at {DEFAULT_STATE_DIR}/license.json before starting the service.\n"
                "Runtime overrides may be placed in /etc/default/sesame-dvr or "
                f"{DEFAULT_STATE_DIR}/sesame-dvr.env.\n"
            ),
        }
        for name, data in generated_files.items():
            add_file_with_parents(tar, name, data, seen_dirs, 0o644)
            total_size += len(data.encode("utf-8"))

        add_file_with_parents(tar, "./usr/sbin/sesame-dvr-update-systemd-run", update_runner(), seen_dirs, 0o755)
        total_size += len(update_runner().encode("utf-8"))

        for source, dest in package_scripts(args):
            raw = source.read_bytes()
            add_file_with_parents(tar, dest, raw, seen_dirs, 0o755)
            total_size += len(raw)

    return buffer.getvalue(), max(1, (total_size + 1023) // 1024)


def build_control_tar(control: str) -> bytes:
    buffer = io.BytesIO()
    with tarfile.open(fileobj=buffer, mode="w:xz", format=tarfile.GNU_FORMAT) as tar:
        add_bytes(tar, "./control", control, 0o644)
        add_bytes(tar, "./postinst", postinst(), 0o755)
        add_bytes(tar, "./prerm", prerm(), 0o755)
        add_bytes(tar, "./postrm", postrm(), 0o755)
    return buffer.getvalue()


def ar_header(name: str, size: int, mode: int = 0o100644) -> bytes:
    safe_name = f"{name}/"
    if len(safe_name) > 16:
        fail(f"ar member name is too long: {name}")
    header = (
        safe_name.ljust(16)
        + "0".rjust(12)
        + "0".rjust(6)
        + "0".rjust(6)
        + oct(mode)[2:].rjust(8)
        + str(size).rjust(10)
        + "`\n"
    )
    return header.encode("ascii")


def write_ar(path: Path, members: Iterable[tuple[str, bytes]]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("wb") as handle:
        handle.write(b"!<arch>\n")
        for name, data in members:
            handle.write(ar_header(name, len(data)))
            handle.write(data)
            if len(data) % 2:
                handle.write(b"\n")


def main() -> None:
    args = parse_args()
    artifact_dir = Path(args.artifact_dir)
    out = Path(args.out)
    contract = read_json(artifact_dir / "artifact.json")
    manifest = read_json(artifact_dir / "manifest.json")

    artifact_entry = (contract.get("files") or {}).get("artifact") or {}
    artifact_rel = safe_relative_path(artifact_entry.get("path"), "files.artifact.path")
    artifact_path = artifact_dir / artifact_rel
    if not artifact_path.is_file():
        fail(f"artifact tarball does not exist: {artifact_path}")
    if artifact_entry.get("format") not in (None, "", "tar.gz"):
        fail(f"deb builder currently expects tar.gz artifact, got {artifact_entry.get('format')!r}")

    target = contract.get("target") if isinstance(contract.get("target"), dict) else {}
    source = contract.get("source") if isinstance(contract.get("source"), dict) else {}
    build_id = args.package_version or contract.get("buildId") or source.get("commitShort") or source.get("commit")
    version = debian_version(str(build_id or "local"))
    arch = debian_arch(target.get("arch"))
    target_label = args.target_label or target.get("distribution") or f"linux-{arch}"

    data_tar, installed_size = build_data_tar(args, artifact_path, contract, manifest)
    control = control_file(version, arch, installed_size, args.maintainer, str(target_label))
    control_tar = build_control_tar(control)

    write_ar(
        out,
        [
            ("debian-binary", b"2.0\n"),
            ("control.tar.xz", control_tar),
            ("data.tar.xz", data_tar),
        ],
    )

    digest = sha256_file(out)
    checksum_path = out.with_suffix(out.suffix + ".sha256")
    checksum_path.write_text(f"{digest}  {out.name}\n", encoding="utf-8")
    print(
        json.dumps(
            {
                "package": out.name,
                "path": str(out),
                "sha256": digest,
                "bytes": out.stat().st_size,
                "checksum": str(checksum_path),
                "version": version,
                "architecture": arch,
            },
            indent=2,
            sort_keys=True,
        )
    )


if __name__ == "__main__":
    main()
