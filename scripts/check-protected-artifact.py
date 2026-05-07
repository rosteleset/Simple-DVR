#!/usr/bin/env python3
"""Validate source-less SesameDVR protected release artifacts."""

from __future__ import annotations

import argparse
import gzip
import json
import re
import struct
import sys
import tarfile
from pathlib import PurePosixPath


FORBIDDEN_CHUNKS = {"Abst", "Dbgi"}
FORBIDDEN_SOURCE_SUFFIXES = {
    ".ex",
    ".exs",
    ".erl",
    ".hrl",
    ".rs",
}
FORBIDDEN_SOURCE_BASENAMES = {
    "Cargo.lock",
    "Cargo.toml",
    "mix.exs",
    "mix.lock",
}
FORBIDDEN_ROOT_DIRS = {
    "_build",
    ".git",
    "deps",
    "docs",
    "native",
    "test",
}
OTP_APPS_WITH_HEADERS = {
    "asn1",
    "common_test",
    "compiler",
    "crypto",
    "debugger",
    "dialyzer",
    "diameter",
    "edoc",
    "eldap",
    "erl_docgen",
    "erl_interface",
    "erts",
    "et",
    "eunit",
    "ftp",
    "inets",
    "kernel",
    "megaco",
    "mnesia",
    "observer",
    "odbc",
    "os_mon",
    "parsetools",
    "public_key",
    "reltool",
    "runtime_tools",
    "sasl",
    "snmp",
    "ssh",
    "ssl",
    "stdlib",
    "syntax_tools",
    "tftp",
    "tools",
    "wx",
    "xmerl",
}


def fail(message: str) -> None:
    print(message, file=sys.stderr)
    raise SystemExit(1)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Check a SesameDVR protected tar.gz artifact for source and debug leaks."
    )
    parser.add_argument("artifact", help="Path to sesame-dvr release tar.gz")
    parser.add_argument(
        "--protected-app",
        default="sesame_dvr",
        help="OTP app whose BEAM files must not contain abstract/debug chunks.",
    )
    return parser.parse_args()


def safe_member_name(name: str) -> bool:
    path = PurePosixPath(name)
    return not path.is_absolute() and ".." not in path.parts


def source_leak_reason(name: str) -> str | None:
    path = PurePosixPath(name)
    parts = path.parts
    basename = path.name

    if not parts:
        return None
    if parts[0] == "__MACOSX" or any(part.startswith("._") for part in parts):
        return "macOS metadata"
    if len(parts) >= 2 and parts[0] == "sesame_dvr" and parts[1] in FORBIDDEN_ROOT_DIRS:
        return f"forbidden release root path sesame_dvr/{parts[1]}"
    if basename in FORBIDDEN_SOURCE_BASENAMES:
        return f"forbidden build/source file {basename}"
    if path.suffix == ".hrl" and release_otp_header(path):
        return None
    if path.suffix in FORBIDDEN_SOURCE_SUFFIXES:
        return f"forbidden source suffix {path.suffix}"
    return None


def release_otp_header(path: PurePosixPath) -> bool:
    parts = path.parts
    if len(parts) < 5 or parts[0] != "sesame_dvr" or parts[1] != "lib":
        return False
    if parts[3] != "include":
        return False

    app_dir = parts[2]
    for app in OTP_APPS_WITH_HEADERS:
        if app_dir == app or app_dir.startswith(f"{app}-"):
            return True

    return False


def beam_chunks(data: bytes) -> list[str]:
    if data[:2] == b"\x1f\x8b":
        try:
            data = gzip.decompress(data)
        except OSError as exc:
            fail(f"invalid gzip-compressed BEAM: {exc}")

    if len(data) < 12 or data[:4] != b"FOR1" or data[8:12] != b"BEAM":
        fail("invalid BEAM file header")

    declared_size = struct.unpack(">I", data[4:8])[0]
    end = min(len(data), declared_size + 8)
    offset = 12
    chunks: list[str] = []

    while offset + 8 <= end:
        chunk_id = data[offset : offset + 4].decode("latin1")
        chunk_size = struct.unpack(">I", data[offset + 4 : offset + 8])[0]
        offset += 8
        if offset + chunk_size > len(data):
            fail(f"invalid BEAM chunk {chunk_id}: truncated")
        chunks.append(chunk_id)
        offset += chunk_size
        offset += (-chunk_size) % 4

    return chunks


def protected_app_beam_re(app: str) -> re.Pattern[str]:
    escaped = re.escape(app)
    return re.compile(rf"^sesame_dvr/lib/{escaped}-[^/]+/ebin/[^/]+\.beam$")


def protected_app_version_re(app: str) -> re.Pattern[str]:
    escaped = re.escape(app)
    return re.compile(rf"^sesame_dvr/lib/{escaped}-[^/]+/priv/server-version\.json$")


def validate_version_info(data: bytes, member_name: str) -> None:
    try:
        version = json.loads(data.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        fail(f"invalid protected version info JSON in {member_name}: {exc}")

    if not isinstance(version, dict):
        fail(f"protected version info must be a JSON object: {member_name}")
    if version.get("protected") is not True:
        fail(f"protected artifact version info is not protected: {member_name}")

    anchor = version.get("anchor")
    if not isinstance(anchor, dict) or not isinstance(anchor.get("required"), bool):
        fail(f"protected artifact version info is missing anchor.required: {member_name}")


def main() -> None:
    args = parse_args()
    app_beam = protected_app_beam_re(args.protected_app)
    version_info = protected_app_version_re(args.protected_app)
    checked_app_beams = 0
    checked_version_info = False

    with tarfile.open(args.artifact, "r:gz") as tar:
        for member in tar:
            if not safe_member_name(member.name):
                fail(f"unsafe artifact member path: {member.name}")

            reason = source_leak_reason(member.name)
            if reason:
                fail(f"artifact contains {reason}: {member.name}")

            if member.isfile() and version_info.match(member.name):
                extracted = tar.extractfile(member)
                if extracted is None:
                    fail(f"cannot read version info member: {member.name}")

                validate_version_info(extracted.read(), member.name)
                checked_version_info = True
                continue

            if not member.isfile() or not app_beam.match(member.name):
                continue

            extracted = tar.extractfile(member)
            if extracted is None:
                fail(f"cannot read BEAM member: {member.name}")

            data = extracted.read()
            chunks = beam_chunks(data)
            leaked = sorted(FORBIDDEN_CHUNKS.intersection(chunks))
            if leaked:
                fail(
                    "artifact contains protected app BEAM debug chunks "
                    f"{','.join(leaked)}: {member.name}"
                )

            checked_app_beams += 1

    if checked_app_beams == 0:
        fail(f"artifact contains no BEAM files for protected app {args.protected_app}")
    if not checked_version_info:
        fail(f"artifact contains no protected version info for app {args.protected_app}")

    print(f"protected artifact check passed: {checked_app_beams} app BEAM files checked")


if __name__ == "__main__":
    try:
        main()
    except tarfile.TarError as exc:
        fail(f"invalid tar artifact: {exc}")
