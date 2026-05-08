#!/usr/bin/env python3
import argparse
import json
import math
import os
import sys
from datetime import datetime, timezone


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Compare SegmentIndex live A/B reports against acceptance thresholds."
    )
    parser.add_argument("--baseline", required=True, help="Baseline live sample or soak summary JSON")
    parser.add_argument("--candidate", required=True, help="Candidate live sample or soak summary JSON")
    parser.add_argument("--out", help="Write JSON acceptance report to path")
    parser.add_argument(
        "--max-p99-ratio",
        type=float,
        default=1.0,
        help="Maximum candidate/baseline entries_in_range p99 ratio. Default: 1.0",
    )
    parser.add_argument(
        "--min-reductions-drop",
        type=float,
        default=0.5,
        help="Minimum SegmentIndex reductions drop fraction. Default: 0.5",
    )
    parser.add_argument(
        "--allow-missing-reductions",
        action="store_true",
        help="Do not fail when one report has no SegmentIndex reductions metric.",
    )
    parser.add_argument(
        "--min-duration-seconds",
        type=int,
        default=0,
        help="Require candidate soak summary to cover at least this duration. Default: 0",
    )
    parser.add_argument(
        "--min-samples",
        type=int,
        default=0,
        help="Require candidate report to contain at least this many samples. Default: 0",
    )
    parser.add_argument(
        "--require-single-version",
        action="store_true",
        help="Require candidate soak summary to contain exactly one build/version value.",
    )
    args = parser.parse_args()

    if args.min_duration_seconds < 0:
        raise SystemExit("--min-duration-seconds must be non-negative")

    if args.min_samples < 0:
        raise SystemExit("--min-samples must be non-negative")

    baseline_raw = load_json(args.baseline)
    candidate_raw = load_json(args.candidate)
    baseline = extract_metrics(baseline_raw, args.baseline)
    candidate = extract_metrics(candidate_raw, args.candidate)

    checks = [
        check_no_failures(candidate),
        check_native_resource(candidate),
        check_errors(candidate),
        check_entries_p99(baseline, candidate, args.max_p99_ratio),
        check_reductions_drop(
            baseline,
            candidate,
            args.min_reductions_drop,
            args.allow_missing_reductions,
        ),
        check_soak_duration(candidate, args.min_duration_seconds),
        check_min_samples(candidate, args.min_samples),
        check_single_version(candidate, args.require_single_version),
    ]

    status = "ok" if all(check["ok"] for check in checks) else "error"

    report = {
        "schema": "sesame-dvr-segment-index-live-ab-acceptance-v1",
        "checkedAt": datetime.now(timezone.utc).replace(microsecond=0).isoformat(),
        "status": status,
        "thresholds": {
            "maxP99Ratio": args.max_p99_ratio,
            "minReductionsDrop": args.min_reductions_drop,
            "allowMissingReductions": args.allow_missing_reductions,
            "minDurationSeconds": args.min_duration_seconds,
            "minSamples": args.min_samples,
            "requireSingleVersion": args.require_single_version,
        },
        "baseline": baseline,
        "candidate": candidate,
        "checks": checks,
    }

    emit(report, args.out)
    return 0 if status == "ok" else 2


def load_json(path):
    with open(path, encoding="utf-8") as handle:
        return json.load(handle)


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


def extract_metrics(data, path):
    schema = str(data.get("schema") or "")

    if schema == "sesame-dvr-segment-index-live-ab-sample-v1":
        profile = data.get("segmentIndexProfile") or {}
        summary = profile.get("summary") or {}
        operation_totals = summary.get("operationTotals") or {}
        cameras = profile.get("cameras") or []
        reductions = numbers(get(camera, "process", "reductionsDelta") for camera in cameras)
        errors = int_or_zero(summary.get("errors")) + operation_error_count(operation_totals)

        return {
            "path": path,
            "schema": schema,
            "collectedAt": data.get("collectedAt"),
            "entriesInRangeP99Us": number_or_none(
                get(operation_totals, "entries_in_range", "p99Us")
            ),
            "segmentIndexReductions": sum(reductions) if reductions else None,
            "nativeResourceMissing": int_or_none(summary.get("nativeResourceMissing")),
            "failures": 0,
            "errors": errors,
            "cameraCount": int_or_none(summary.get("cameras")),
            "running": int_or_none(summary.get("running")),
        }

    if schema == "sesame-dvr-segment-index-live-soak-summary-v1":
        return {
            "path": path,
            "schema": schema,
            "collectedAt": data.get("summarizedAt"),
            "entriesInRangeP99Us": number_or_none(data.get("entriesInRangeP99UsMax")),
            "segmentIndexReductions": number_or_none(
                data.get("segmentIndexReductionsDeltaAvg")
            ),
            "nativeResourceMissing": int_or_none(data.get("nativeResourceMissingMax")),
            "failures": int_or_zero(data.get("failures")),
            "errors": 0,
            "samples": int_or_none(data.get("samples")),
            "observedDurationSeconds": number_or_none(data.get("observedDurationSeconds")),
            "completedRequestedWindow": bool_or_none(data.get("completedRequestedWindow")),
            "versionValues": string_list(data.get("versionValues")),
        }

    raise SystemExit(f"Unsupported report schema in {path}: {schema or '<missing>'}")


def operation_error_count(operation_totals):
    total = 0
    for stats in operation_totals.values():
        total += int_or_zero(get(stats, "errors"))
    return total


def check_no_failures(candidate):
    failures = int_or_zero(candidate.get("failures"))
    return {
        "name": "no_failures",
        "ok": failures == 0,
        "actual": failures,
        "expected": 0,
    }


def check_native_resource(candidate):
    missing = candidate.get("nativeResourceMissing")
    return {
        "name": "native_resource_present",
        "ok": missing == 0,
        "actual": missing,
        "expected": 0,
    }


def check_errors(candidate):
    errors = int_or_zero(candidate.get("errors"))
    return {
        "name": "no_operation_errors",
        "ok": errors == 0,
        "actual": errors,
        "expected": 0,
    }


def check_entries_p99(baseline, candidate, max_ratio):
    base = baseline.get("entriesInRangeP99Us")
    cand = candidate.get("entriesInRangeP99Us")
    ratio = safe_ratio(cand, base)
    ok = is_number(base) and is_number(cand) and ratio <= max_ratio

    return {
        "name": "entries_in_range_p99_not_worse",
        "ok": ok,
        "baselineUs": base,
        "candidateUs": cand,
        "ratio": ratio,
        "maxRatio": max_ratio,
    }


def check_reductions_drop(baseline, candidate, min_drop, allow_missing):
    base = baseline.get("segmentIndexReductions")
    cand = candidate.get("segmentIndexReductions")
    ratio = safe_ratio(cand, base)
    drop = None if ratio is None else 1.0 - ratio
    ok = is_number(base) and is_number(cand) and drop >= min_drop

    if allow_missing and (not is_number(base) or not is_number(cand)):
        ok = True

    return {
        "name": "segment_index_reductions_drop",
        "ok": ok,
        "baseline": base,
        "candidate": cand,
        "ratio": ratio,
        "drop": drop,
        "minDrop": min_drop,
        "allowMissing": allow_missing,
    }


def check_soak_duration(candidate, min_duration_seconds):
    if min_duration_seconds <= 0:
        return {
            "name": "soak_duration",
            "ok": True,
            "skipped": True,
            "minDurationSeconds": min_duration_seconds,
        }

    observed = candidate.get("observedDurationSeconds")
    completed = candidate.get("completedRequestedWindow")
    ok = (
        candidate.get("schema") == "sesame-dvr-segment-index-live-soak-summary-v1"
        and is_number(observed)
        and observed >= min_duration_seconds
        and completed is True
    )

    return {
        "name": "soak_duration",
        "ok": ok,
        "schema": candidate.get("schema"),
        "observedDurationSeconds": observed,
        "completedRequestedWindow": completed,
        "minDurationSeconds": min_duration_seconds,
    }


def check_min_samples(candidate, min_samples):
    if min_samples <= 0:
        return {
            "name": "min_samples",
            "ok": True,
            "skipped": True,
            "minSamples": min_samples,
        }

    samples = candidate.get("samples")
    ok = is_number(samples) and samples >= min_samples

    return {
        "name": "min_samples",
        "ok": ok,
        "actual": samples,
        "minSamples": min_samples,
    }


def check_single_version(candidate, require_single_version):
    if not require_single_version:
        return {
            "name": "single_version",
            "ok": True,
            "skipped": True,
            "requireSingleVersion": require_single_version,
        }

    version_values = candidate.get("versionValues") or []
    ok = (
        candidate.get("schema") == "sesame-dvr-segment-index-live-soak-summary-v1"
        and len(version_values) == 1
    )

    return {
        "name": "single_version",
        "ok": ok,
        "schema": candidate.get("schema"),
        "versionValues": version_values,
        "requireSingleVersion": require_single_version,
    }


def numbers(values):
    return [value for value in (number_or_none(value) for value in values) if value is not None]


def number_or_none(value):
    if isinstance(value, bool):
        return None
    if isinstance(value, (int, float)) and math.isfinite(float(value)):
        return value
    return None


def int_or_none(value):
    if isinstance(value, bool):
        return None
    if isinstance(value, int):
        return value
    return None


def bool_or_none(value):
    return value if isinstance(value, bool) else None


def string_list(value):
    if not isinstance(value, list):
        return []
    return [item for item in value if isinstance(item, str) and item != ""]


def int_or_zero(value):
    return value if isinstance(value, int) and not isinstance(value, bool) else 0


def is_number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def safe_ratio(left, right):
    if not is_number(left) or not is_number(right) or right == 0:
        return None
    return left / right


def emit(report, path):
    body = json.dumps(report, ensure_ascii=False, indent=2) + "\n"

    if path:
        os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(body)
        print(f"Wrote SegmentIndex live A/B acceptance report: {path}")
    else:
        print(body, end="")


if __name__ == "__main__":
    sys.exit(main())
