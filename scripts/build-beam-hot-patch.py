#!/usr/bin/env python3
"""Build a strict SesameDVR beam_hot_patch manifest from two release dirs."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import sys
from datetime import datetime, timezone
from pathlib import Path


DENIED_PARTS = {
    "erts",
    "priv",
    "releases",
}

DENIED_SUFFIXES = {
    ".so",
    ".dylib",
}

IGNORED_RELEASE_METADATA_PATHS = {
    "releases/COOKIE",
}

STATIC_PRIV_ROOTS = {
    "admin",
    "dashboard",
    "i18n",
    "player",
}


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from-release", required=True, type=Path)
    parser.add_argument("--to-release", required=True, type=Path)
    parser.add_argument("--out-dir", required=True, type=Path)
    parser.add_argument("--patch-id", required=True)
    parser.add_argument("--from-build-id", required=True)
    parser.add_argument("--to-build-id", required=True)
    parser.add_argument("--commit-sha", required=True)
    parser.add_argument("--allow-module", action="append", default=[])
    parser.add_argument("--quiesce", action="append", default=[])
    parser.add_argument("--update-channel", default="release")
    return parser.parse_args()


def files(root: Path) -> dict[str, Path]:
    result: dict[str, Path] = {}
    for path in root.rglob("*"):
        if path.is_file():
            result[path.relative_to(root).as_posix()] = path
    return result


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def beam_filename(module: str) -> str:
    name = module if module.startswith("Elixir.") else f"Elixir.{module}"
    return f"{name}.beam"


def module_from_beam_path(path: str) -> str | None:
    name = Path(path).name
    if not name.startswith("Elixir.") or not name.endswith(".beam"):
        return None
    return name[: -len(".beam")].removeprefix("Elixir.")


def changed_paths(from_root: Path, to_root: Path) -> list[str]:
    old = files(from_root)
    new = files(to_root)
    changed: list[str] = []

    for rel, new_path in new.items():
        old_path = old.get(rel)
        if old_path is None or sha256(old_path) != sha256(new_path):
            changed.append(rel)

    removed = sorted(set(old) - set(new))
    if removed:
        raise SystemExit(f"hot patch cannot remove files: {removed[:20]}")

    return sorted(changed)


def ignored_release_metadata_path(rel: str) -> bool:
    if rel in IGNORED_RELEASE_METADATA_PATHS:
        return True

    parts = Path(rel).parts
    return (
        len(parts) == 4
        and parts[0] == "lib"
        and parts[2] == "priv"
        and parts[3] == "server-version.json"
    )


def validate_changed_path(rel: str, allowed_modules: set[str]) -> str:
    path = Path(rel)
    parts = set(path.parts)
    suffix = path.suffix

    if parts & DENIED_PARTS or suffix in DENIED_SUFFIXES:
        raise SystemExit(f"hot patch forbidden path changed: {rel}")

    module = module_from_beam_path(rel)
    if module is None:
        raise SystemExit(f"hot patch can only include allowlisted .beam files, got: {rel}")

    if module not in allowed_modules:
        raise SystemExit(f"changed beam is not in allowlist: {module} ({rel})")

    return module


def static_release_path(rel: str) -> bool:
    path = Path(rel)
    parts = path.parts

    return (
        len(parts) >= 5
        and parts[0] == "lib"
        and parts[2] == "priv"
        and parts[3] in STATIC_PRIV_ROOTS
        and path.suffix not in DENIED_SUFFIXES
    )


def main() -> int:
    args = parse_args()
    allowed_modules = set(args.allow_module)

    args.out_dir.mkdir(parents=True, exist_ok=True)
    beams_dir = args.out_dir / "beams"
    beams_dir.mkdir(parents=True, exist_ok=True)
    static_dir = args.out_dir / "static"
    static_dir.mkdir(parents=True, exist_ok=True)

    changed = changed_paths(args.from_release, args.to_release)
    beam_files = []
    static_files = []

    for rel in changed:
        if ignored_release_metadata_path(rel):
            continue

        if static_release_path(rel):
            src = args.to_release / rel
            if src.is_symlink():
                raise SystemExit(f"hot patch static file cannot be a symlink: {rel}")

            dst = static_dir / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)
            data = dst.read_bytes()
            static_files.append(
                {
                    "path": rel,
                    "patchPath": dst.relative_to(args.out_dir).as_posix(),
                    "sha256": hashlib.sha256(data).hexdigest(),
                    "bytes": len(data),
                }
            )
            continue

        if not allowed_modules:
            raise SystemExit("changed beam requires at least one --allow-module")

        module = validate_changed_path(rel, allowed_modules)
        src = args.to_release / rel
        dst = beams_dir / beam_filename(module)
        shutil.copy2(src, dst)
        data = dst.read_bytes()
        beam_files.append(
            {
                "module": module,
                "path": dst.relative_to(args.out_dir).as_posix(),
                "sha256": hashlib.sha256(data).hexdigest(),
                "bytes": len(data),
            }
        )

    manifest = {
        "schema": "sesame-dvr-beam-hot-patch-v1",
        "artifactType": "beam_hot_patch",
        "patchId": args.patch_id,
        "fromBuildId": args.from_build_id,
        "toBuildId": args.to_build_id,
        "commitSha": args.commit_sha,
        "moduleAllowlist": sorted(allowed_modules),
        "requiresQuiesce": args.quiesce,
        "beamFiles": beam_files,
        "staticFiles": static_files,
        "deniesRestart": True,
        "updateChannel": args.update_channel,
        "createdAt": datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
    }

    manifest_path = args.out_dir / "manifest.json"
    manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
    print(manifest_path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
