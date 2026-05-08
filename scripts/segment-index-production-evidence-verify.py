#!/usr/bin/env python3
import argparse
import json
import os
import sys
from datetime import datetime, timezone


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Verify a SegmentIndex production evidence bundle."
    )
    parser.add_argument(
        "--bundle",
        required=True,
        help="Evidence directory produced by segment-index-production-evidence.sh.",
    )
    parser.add_argument("--out", help="Write JSON verification report to path.")
    parser.add_argument(
        "--require-soak",
        action="store_true",
        help="Require live-soak/summary.json and live-soak-acceptance.json.",
    )
    parser.add_argument(
        "--require-anchor-overhead",
        action="store_true",
        help="Require anchor-overhead.json with withinNoise.ok == true.",
    )
    parser.add_argument(
        "--min-duration-seconds",
        type=int,
        default=0,
        help="Minimum observedDurationSeconds for required soak evidence. Default: 0.",
    )
    parser.add_argument(
        "--min-samples",
        type=int,
        default=0,
        help="Minimum samples for required soak evidence. Default: 0.",
    )
    parser.add_argument(
        "--require-single-version",
        action="store_true",
        help="Require required soak evidence to contain exactly one versionValues entry.",
    )
    args = parser.parse_args()

    if args.min_duration_seconds < 0:
        raise SystemExit("--min-duration-seconds must be non-negative")

    if args.min_samples < 0:
        raise SystemExit("--min-samples must be non-negative")

    bundle = os.path.abspath(args.bundle)
    manifest_path = os.path.join(bundle, "manifest.json")
    manifest, manifest_read_check = load_manifest(manifest_path)

    checks = [
        manifest_read_check,
        check_schema("manifest_schema", manifest, "sesame-dvr-segment-index-production-evidence-v1"),
        check_manifest_status(manifest),
        check_manifest_file_entries(bundle, manifest),
        check_live_sample(bundle),
        check_acceptance_report(bundle, "live-acceptance.json", required=bool(manifest.get("baseline"))),
        check_soak_summary(
            bundle,
            required=args.require_soak,
            min_duration_seconds=args.min_duration_seconds,
            min_samples=args.min_samples,
            require_single_version=args.require_single_version,
        ),
        check_acceptance_report(bundle, "live-soak-acceptance.json", required=args.require_soak),
        check_anchor_overhead(bundle, required=args.require_anchor_overhead),
    ]

    status = "ok" if all(check["ok"] for check in checks) else "error"
    report = {
        "schema": "sesame-dvr-segment-index-production-evidence-verify-v1",
        "checkedAt": datetime.now(timezone.utc).replace(microsecond=0).isoformat(),
        "status": status,
        "bundle": bundle,
        "thresholds": {
            "requireSoak": args.require_soak,
            "requireAnchorOverhead": args.require_anchor_overhead,
            "minDurationSeconds": args.min_duration_seconds,
            "minSamples": args.min_samples,
            "requireSingleVersion": args.require_single_version,
        },
        "checks": checks,
    }

    emit(report, args.out)
    return 0 if status == "ok" else 2


def load_json(path):
    with open(path, encoding="utf-8") as handle:
        return json.load(handle)


def load_manifest(path):
    try:
        return load_json(path), {"name": "manifest_readable", "ok": True, "path": path}
    except FileNotFoundError:
        return {}, {"name": "manifest_readable", "ok": False, "path": path, "reason": "missing"}
    except json.JSONDecodeError as exc:
        return {}, {"name": "manifest_readable", "ok": False, "path": path, "reason": str(exc)}


def load_json_optional(path):
    try:
        return load_json(path)
    except FileNotFoundError:
        return None
    except json.JSONDecodeError as exc:
        return {"_json_error": str(exc)}


def check_schema(name, data, expected):
    actual = data.get("schema") if isinstance(data, dict) else None
    return {
        "name": name,
        "ok": actual == expected,
        "actual": actual,
        "expected": expected,
    }


def check_manifest_status(manifest):
    status = manifest.get("status")
    return {
        "name": "manifest_status",
        "ok": status == "ok",
        "actual": status,
        "expected": "ok",
    }


def check_manifest_file_entries(bundle, manifest):
    missing = []
    invalid = []

    for entry in manifest.get("files") or []:
        role = entry.get("role")
        path = entry.get("path")
        expected_exists = entry.get("exists")

        if not path:
            continue

        actual_exists = os.path.exists(path)
        if expected_exists is True and not actual_exists:
            missing.append({"role": role, "path": path})

        if actual_exists and not os.path.abspath(path).startswith(bundle + os.sep):
            invalid.append({"role": role, "path": path, "reason": "outside_bundle"})

    return {
        "name": "manifest_file_entries",
        "ok": not missing and not invalid,
        "missing": missing,
        "invalid": invalid,
    }


def check_live_sample(bundle):
    path = os.path.join(bundle, "live-sample.json")
    data = load_json_optional(path)

    if data is None:
        return {"name": "live_sample", "ok": False, "path": path, "reason": "missing"}

    if "_json_error" in data:
        return {"name": "live_sample", "ok": False, "path": path, "reason": data["_json_error"]}

    schema_ok = data.get("schema") == "sesame-dvr-segment-index-live-ab-sample-v1"
    missing = get(data, "segmentIndexProfile", "summary", "nativeResourceMissing")
    errors = operation_error_count(get(data, "segmentIndexProfile", "summary", "operationTotals") or {})

    return {
        "name": "live_sample",
        "ok": schema_ok and missing == 0 and errors == 0,
        "path": path,
        "schema": data.get("schema"),
        "nativeResourceMissing": missing,
        "operationErrors": errors,
    }


def check_acceptance_report(bundle, filename, required):
    path = os.path.join(bundle, filename)
    data = load_json_optional(path)

    if data is None:
        return {
            "name": filename,
            "ok": not required,
            "required": required,
            "path": path,
            "skipped": not required,
            "reason": "missing",
        }

    if "_json_error" in data:
        return {"name": filename, "ok": False, "required": required, "path": path, "reason": data["_json_error"]}

    return {
        "name": filename,
        "ok": data.get("schema") == "sesame-dvr-segment-index-live-ab-acceptance-v1"
        and data.get("status") == "ok",
        "required": required,
        "path": path,
        "schema": data.get("schema"),
        "status": data.get("status"),
    }


def check_soak_summary(bundle, required, min_duration_seconds, min_samples, require_single_version):
    path = os.path.join(bundle, "live-soak", "summary.json")
    data = load_json_optional(path)

    if data is None:
        return {
            "name": "live_soak_summary",
            "ok": not required,
            "required": required,
            "path": path,
            "skipped": not required,
            "reason": "missing",
        }

    if "_json_error" in data:
        return {
            "name": "live_soak_summary",
            "ok": False,
            "required": required,
            "path": path,
            "reason": data["_json_error"],
        }

    version_values = string_list(data.get("versionValues"))
    observed = number_or_none(data.get("observedDurationSeconds"))
    samples = int_or_none(data.get("samples"))

    ok = (
        data.get("schema") == "sesame-dvr-segment-index-live-soak-summary-v1"
        and int_or_zero(data.get("failures")) == 0
        and data.get("nativeResourceMissingMax") in (0, None)
        and (not min_duration_seconds or (is_number(observed) and observed >= min_duration_seconds))
        and data.get("completedRequestedWindow") is True
        and (not min_samples or (is_number(samples) and samples >= min_samples))
        and (not require_single_version or len(version_values) == 1)
    )

    return {
        "name": "live_soak_summary",
        "ok": ok,
        "required": required,
        "path": path,
        "schema": data.get("schema"),
        "failures": data.get("failures"),
        "nativeResourceMissingMax": data.get("nativeResourceMissingMax"),
        "observedDurationSeconds": observed,
        "minDurationSeconds": min_duration_seconds,
        "completedRequestedWindow": data.get("completedRequestedWindow"),
        "samples": samples,
        "minSamples": min_samples,
        "versionValues": version_values,
        "requireSingleVersion": require_single_version,
    }


def check_anchor_overhead(bundle, required):
    path = os.path.join(bundle, "anchor-overhead.json")
    data = load_json_optional(path)

    if data is None:
        return {
            "name": "anchor_overhead",
            "ok": not required,
            "required": required,
            "path": path,
            "skipped": not required,
            "reason": "missing",
        }

    if "_json_error" in data:
        return {
            "name": "anchor_overhead",
            "ok": False,
            "required": required,
            "path": path,
            "reason": data["_json_error"],
        }

    within_noise = get(data, "withinNoise", "ok")
    return {
        "name": "anchor_overhead",
        "ok": data.get("schema") == "sesame-dvr-segment-index-anchor-overhead-v1"
        and within_noise is True,
        "required": required,
        "path": path,
        "schema": data.get("schema"),
        "withinNoiseOk": within_noise,
    }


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


def operation_error_count(operation_totals):
    total = 0
    if not isinstance(operation_totals, dict):
        return total

    for stats in operation_totals.values():
        total += int_or_zero(get(stats, "errors"))

    return total


def number_or_none(value):
    if isinstance(value, bool):
        return None
    if isinstance(value, (int, float)):
        return value
    return None


def int_or_none(value):
    if isinstance(value, bool):
        return None
    if isinstance(value, int):
        return value
    return None


def int_or_zero(value):
    return value if isinstance(value, int) and not isinstance(value, bool) else 0


def is_number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def string_list(value):
    if not isinstance(value, list):
        return []
    return [item for item in value if isinstance(item, str) and item != ""]


def emit(report, path):
    body = json.dumps(report, ensure_ascii=False, indent=2) + "\n"

    if path:
        os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(body)
        print(f"Wrote SegmentIndex production evidence verification: {path}")
    else:
        print(body, end="")


if __name__ == "__main__":
    sys.exit(main())
