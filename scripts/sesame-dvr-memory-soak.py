#!/usr/bin/env python3
import glob
import json
import os
import subprocess
import sys
import time
import urllib.request
from datetime import datetime, timezone


def env_values(path):
    values = {}

    try:
        with open(path, "r", encoding="utf-8") as fh:
            for line in fh:
                line = line.strip()

                if not line or line.startswith("#") or "=" not in line:
                    continue

                key, value = line.split("=", 1)
                values[key] = value.strip().strip(chr(34)).strip(chr(39))
    except OSError:
        pass

    return values


def main_pid():
    service = os.environ.get("SESAME_DVR_SOAK_SERVICE") or os.environ.get("SIMPLE_DVR_SOAK_SERVICE") or "sesame-dvr"
    out = subprocess.run(
        ["systemctl", "show", "-p", "MainPID", "--value", service],
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    )
    return out.stdout.strip()


def smaps(pid):
    result = {"Rss": 0, "Anonymous": 0, "Private_Dirty": 0, "Swap": 0}

    try:
        with open(f"/proc/{pid}/smaps_rollup", "r", encoding="utf-8") as fh:
            for line in fh:
                for key in list(result):
                    if line.startswith(key + ":"):
                        result[key] = int(line.split()[1])
    except OSError:
        pass

    return result


def smaps_anonymous_details(pid):
    result = {
        "anonMapCount": 0,
        "anonPrivateDirty": 0,
        "anonSize": 0,
        "anonMapsGe8Mb": 0,
    }
    current_name = None
    current_size = 0
    current_private_dirty = 0

    def flush():
        if current_name != "[anon]":
            return

        result["anonMapCount"] += 1
        result["anonPrivateDirty"] += current_private_dirty
        result["anonSize"] += current_size

        if current_size >= 8192:
            result["anonMapsGe8Mb"] += 1

    try:
        with open(f"/proc/{pid}/smaps", "r", encoding="utf-8") as fh:
            for line in fh:
                if line and line[0] in "0123456789abcdef":
                    flush()
                    parts = line.split()
                    current_name = parts[5] if len(parts) >= 6 else "[anon]"
                    current_size = 0
                    current_private_dirty = 0
                    continue

                if line.startswith("Size:"):
                    current_size = int(line.split()[1])
                elif line.startswith("Private_Dirty:"):
                    current_private_dirty = int(line.split()[1])

            flush()
    except OSError:
        pass

    return result


def proc_status(pid):
    result = {"VmData": 0, "Threads": 0}

    try:
        with open(f"/proc/{pid}/status", "r", encoding="utf-8") as fh:
            for line in fh:
                if line.startswith("VmData:"):
                    result["VmData"] = int(line.split()[1])
                elif line.startswith("Threads:"):
                    result["Threads"] = int(line.split()[1])
    except OSError:
        pass

    return result


def fd_counts(pid):
    total = 0
    deleted_index = 0

    for fd in glob.glob(f"/proc/{pid}/fd/*"):
        try:
            target = os.readlink(fd)
        except OSError:
            continue

        total += 1

        if "index.m3u8 (deleted)" in target:
            deleted_index += 1

    return total, deleted_index


def status_snapshot(port, token):
    result = {
        "beamTotal": 0,
        "beamProcess": 0,
        "beamMq": 0,
        "segmentPending": 0,
        "segmentStaleDrops": 0,
    }

    try:
        req = urllib.request.Request(
            f"http://127.0.0.1:{port}/api/system/status?debug=true&cache_ttl_ms=0",
            headers={"x-management-token": token},
        )

        with urllib.request.urlopen(req, timeout=10) as response:
            data = json.loads(response.read().decode("utf-8"))

        memory = data.get("memory", {})
        beam = data.get("processes", {}).get("beam", {}).get("summary", {})
        watcher = data.get("segmentWatcher", {}) or {}

        result.update(
            {
                "beamTotal": memory.get("beamTotalBytes", 0),
                "beamProcess": memory.get("beamProcessBytes", 0),
                "beamMq": beam.get("totalMessageQueueLen", 0),
                "segmentPending": watcher.get("pendingSegments", 0),
                "segmentStaleDrops": watcher.get("staleMessageDrops", 0),
            }
        )
    except Exception:
        pass

    return result


def journal_count(start_since, pattern):
    service = os.environ.get("SESAME_DVR_SOAK_SERVICE") or os.environ.get("SIMPLE_DVR_SOAK_SERVICE") or "sesame-dvr"
    cmd = [
        "journalctl",
        "-u",
        service,
        "--since",
        start_since,
        "--no-pager",
        "--grep",
        pattern,
    ]
    proc = subprocess.run(cmd, text=True, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)

    if proc.returncode not in (0, 1):
        return 0

    return sum(
        1
        for line in proc.stdout.splitlines()
        if line.strip() and not line.startswith("-- No entries")
    )


def run(log_path, samples, interval_seconds, start_since):
    env_path = (
        os.environ.get("SESAME_DVR_ENV_PATH")
        or os.environ.get("SIMPLE_DVR_ENV_PATH")
        or "/var/lib/sesame-dvr/sesame-dvr.env"
    )
    env = env_values(env_path)
    port = env.get("PORT", "3000")
    token = env.get("SESAME_DVR_MANAGEMENT_TOKEN") or env.get("SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN", "")

    header = [
        "ts",
        "pid",
        "rss_kb",
        "anon_kb",
        "private_dirty_kb",
        "swap_kb",
        "vm_data_kb",
        "thread_count",
        "anon_map_count",
        "anon_private_dirty_kb",
        "anon_maps_ge_8mb",
        "beam_total_bytes",
        "beam_process_bytes",
        "beam_mq",
        "segment_pending",
        "segment_stale_drops",
        "fd_count",
        "deleted_index_fds",
        "duration_warnings_since_restart",
        "starts_since_restart",
        "stops_since_restart",
    ]

    with open(log_path, "w", encoding="utf-8") as log:
        log.write("\t".join(header) + "\n")
        log.flush()

        for _ in range(samples):
            pid = main_pid()
            rollup = smaps(pid) if pid else {"Rss": 0, "Anonymous": 0, "Private_Dirty": 0, "Swap": 0}
            anon_details = smaps_anonymous_details(pid) if pid else {
                "anonMapCount": 0,
                "anonPrivateDirty": 0,
                "anonMapsGe8Mb": 0,
            }
            status_proc = proc_status(pid) if pid else {"VmData": 0, "Threads": 0}
            fd_total, deleted_index = fd_counts(pid) if pid else (0, 0)
            status = status_snapshot(port, token)

            row = [
                datetime.now(timezone.utc).isoformat(),
                pid,
                rollup["Rss"],
                rollup["Anonymous"],
                rollup["Private_Dirty"],
                rollup["Swap"],
                status_proc["VmData"],
                status_proc["Threads"],
                anon_details["anonMapCount"],
                anon_details["anonPrivateDirty"],
                anon_details["anonMapsGe8Mb"],
                status["beamTotal"],
                status["beamProcess"],
                status["beamMq"],
                status["segmentPending"],
                status["segmentStaleDrops"],
                fd_total,
                deleted_index,
                journal_count(start_since, "Application provided duration"),
                journal_count(start_since, "Starting ffmpeg_nif"),
                journal_count(start_since, "Stopping ffmpeg_nif"),
            ]
            log.write("\t".join(map(str, row)) + "\n")
            log.flush()
            time.sleep(interval_seconds)


if __name__ == "__main__":
    run(
        sys.argv[1],
        int(os.environ.get("SESAME_DVR_SOAK_SAMPLES") or os.environ.get("SIMPLE_DVR_SOAK_SAMPLES", "360")),
        int(
            os.environ.get("SESAME_DVR_SOAK_INTERVAL_SECONDS")
            or os.environ.get("SIMPLE_DVR_SOAK_INTERVAL_SECONDS", "60")
        ),
        os.environ.get("SESAME_DVR_SOAK_SINCE")
        or os.environ.get("SIMPLE_DVR_SOAK_SINCE", "2026-04-30 10:17:17"),
    )
