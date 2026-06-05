#!/usr/bin/env bash
set -euo pipefail

BASE_URL="http://127.0.0.1:3000"
TOKEN=""
TOKEN_ENV="/var/lib/sesame-dvr/sesame-dvr.env"
CAMERA="sukhum_svalka"
START_ISO=""
END_ISO=""
START_UNIX=""
MP4_DURATION="4"
API_REPEATS="3"
API_SLEEP="5"
STATUS_SAMPLES="3"
STATUS_INTERVAL="30"
CPU_INTERVAL="5"
CPU_SAMPLES="6"
DIRECT_REPEATS="3"
OUTPUT_DIR="/var/lib/sesame-dvr/benchmarks"
OUTPUT_FILE=""
LOG_FILE=""
SUMMARY_FILE=""
DONE_FILE=""
PROGRESS_FILE=""
SSH_SAFE=0
RUN_MEDIA=1
RUN_CPU=1
RUN_DIRECT=1
RUN_RETENTION=1
CURL_CONNECT_TIMEOUT="5"
CURL_MAX_TIME="30"
RPC_TIMEOUT="30"
DIRECT_TIMEOUT="60"
STARTED_AT="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
LAST_PHASE="init"

usage() {
  cat <<'USAGE'
Usage:
  sesame-dvr-build-benchmark.sh [options]

Runs a comparable Sesame DVR build benchmark on the target node.

Options:
  --base-url URL             Local API URL, default http://127.0.0.1:3000
  --token TOKEN              Management token. If omitted, read TOKEN_ENV.
  --token-env PATH           Env file with SESAME_DVR_MANAGEMENT_TOKEN.
  --camera NAME              Camera used for media probes, default sukhum_svalka.
  --start ISO8601            Archive range start, default previous full UTC hour.
  --end ISO8601              Archive range end, default start + 1 hour.
  --mp4-duration SECONDS     MP4 export duration, default 4.
  --api-repeats N            Repeated API latency rounds, default 3.
  --api-sleep SECONDS        Pause between API rounds, default 5.
  --status-samples N         Status samples for recovery/stability, default 3.
  --status-interval SECONDS  Pause between status samples, default 30.
  --cpu-interval SECONDS     pidstat interval, default 5.
  --cpu-samples N            pidstat samples, default 6.
  --direct-repeats N         Direct catalog lookup repeats, default 3.
  --output-dir DIR           Directory for JSON reports, default /var/lib/sesame-dvr/benchmarks.
  --output-file PATH         Exact JSON output path.
  --log-file PATH            Redirect stdout/stderr to a server-side log file.
  --ssh-safe                 Avoid nested-SSH stdout hangs: log on server and write .done/.summary files.
  --curl-connect-timeout S   curl connect timeout, default 5.
  --curl-max-time S          curl total request timeout, default 30.
  --rpc-timeout S            release RPC timeout, default 30.
  --direct-timeout S         direct lookup RPC timeout, default 60.
  --skip-media               Do not call media endpoints.
  --skip-cpu                 Do not run pidstat.
  --skip-direct              Do not run internal direct catalog lookup.
  --skip-retention-rpc       Do not collect direct Retention Scheduler/DeleteQueue RPC samples.
  -h, --help                 Show help.

SSH example:
  OUT="/var/lib/sesame-dvr/benchmarks/build-benchmark-$(date -u +%Y%m%dT%H%M%SZ).json"
  ssh root@isdn.sesameware.com \
    "ssh -T root@sesamedvr-node1.apsny.camera 'bash -s -- --camera sukhum_svalka --start 2026-05-31T12:00:00Z --end 2026-05-31T13:00:00Z --output-file $OUT --ssh-safe'" \
    < scripts/sesame-dvr-build-benchmark.sh
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --base-url) BASE_URL="$2"; shift 2 ;;
    --token) TOKEN="$2"; shift 2 ;;
    --token-env) TOKEN_ENV="$2"; shift 2 ;;
    --camera) CAMERA="$2"; shift 2 ;;
    --start) START_ISO="$2"; shift 2 ;;
    --end) END_ISO="$2"; shift 2 ;;
    --mp4-duration) MP4_DURATION="$2"; shift 2 ;;
    --api-repeats) API_REPEATS="$2"; shift 2 ;;
    --api-sleep) API_SLEEP="$2"; shift 2 ;;
    --status-samples) STATUS_SAMPLES="$2"; shift 2 ;;
    --status-interval) STATUS_INTERVAL="$2"; shift 2 ;;
    --cpu-interval) CPU_INTERVAL="$2"; shift 2 ;;
    --cpu-samples) CPU_SAMPLES="$2"; shift 2 ;;
    --direct-repeats) DIRECT_REPEATS="$2"; shift 2 ;;
    --output-dir) OUTPUT_DIR="$2"; shift 2 ;;
    --output-file) OUTPUT_FILE="$2"; shift 2 ;;
    --log-file) LOG_FILE="$2"; shift 2 ;;
    --ssh-safe) SSH_SAFE=1; shift ;;
    --curl-connect-timeout) CURL_CONNECT_TIMEOUT="$2"; shift 2 ;;
    --curl-max-time) CURL_MAX_TIME="$2"; shift 2 ;;
    --rpc-timeout) RPC_TIMEOUT="$2"; shift 2 ;;
    --direct-timeout) DIRECT_TIMEOUT="$2"; shift 2 ;;
    --skip-media) RUN_MEDIA=0; shift ;;
    --skip-cpu) RUN_CPU=0; shift ;;
    --skip-direct) RUN_DIRECT=0; shift ;;
    --skip-retention-rpc) RUN_RETENTION=0; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Missing required command: $1" >&2
    exit 2
  fi
}

require_cmd curl
require_cmd jq
require_cmd date
require_cmd wc

if [[ -z "$TOKEN" && -r "$TOKEN_ENV" ]]; then
  TOKEN=$(
    grep -E '^SESAME_DVR_MANAGEMENT_TOKEN=' "$TOKEN_ENV" | tail -n1 |
      cut -d= -f2- | sed -E 's/^"//; s/"$//'
  )
fi

if [[ -z "$TOKEN" ]]; then
  echo "Management token is required; pass --token or --token-env" >&2
  exit 2
fi

if [[ -z "$START_ISO" || -z "$END_ISO" ]]; then
  end_default=$(( (($(date -u +%s) / 3600) - 1) * 3600 ))
  start_default=$(( end_default - 3600 ))
  START_ISO=${START_ISO:-$(date -u -d "@$start_default" '+%Y-%m-%dT%H:%M:%SZ')}
  END_ISO=${END_ISO:-$(date -u -d "@$end_default" '+%Y-%m-%dT%H:%M:%SZ')}
fi

if [[ -z "$START_UNIX" ]]; then
  START_UNIX=$(date -u -d "$START_ISO" '+%s')
fi

END_UNIX=$(date -u -d "$END_ISO" '+%s')
CAPTURED_AT=$(date -u '+%Y-%m-%dT%H:%M:%SZ')
TMP_DIR=$(mktemp -d)

cleanup() {
  local rc=$?
  local finished tmp

  rm -rf "$TMP_DIR"

  if [[ -n "$DONE_FILE" ]]; then
    finished=$(date -u '+%Y-%m-%dT%H:%M:%SZ')
    tmp="${DONE_FILE}.tmp.$$"

    {
      printf 'exitCode=%s\n' "$rc"
      printf 'startedAt=%s\n' "$STARTED_AT"
      printf 'finishedAt=%s\n' "$finished"
      printf 'lastPhase=%s\n' "$LAST_PHASE"
      printf 'outputFile=%s\n' "$OUTPUT_FILE"
      [[ -n "$SUMMARY_FILE" ]] && printf 'summaryFile=%s\n' "$SUMMARY_FILE"
      [[ -n "$LOG_FILE" ]] && printf 'logFile=%s\n' "$LOG_FILE"
      [[ -n "$PROGRESS_FILE" ]] && printf 'progressFile=%s\n' "$PROGRESS_FILE"
      true
    } >"$tmp" && mv "$tmp" "$DONE_FILE" || true
  fi

  exit "$rc"
}

phase() {
  local now tmp

  LAST_PHASE="$*"
  now=$(date -u '+%Y-%m-%dT%H:%M:%SZ')
  echo "[$now] phase: $LAST_PHASE" >&2

  if [[ -n "$PROGRESS_FILE" ]]; then
    tmp="${PROGRESS_FILE}.tmp.$$"

    {
      printf 'startedAt=%s\n' "$STARTED_AT"
      printf 'updatedAt=%s\n' "$now"
      printf 'phase=%s\n' "$LAST_PHASE"
      printf 'outputFile=%s\n' "$OUTPUT_FILE"
      [[ -n "$SUMMARY_FILE" ]] && printf 'summaryFile=%s\n' "$SUMMARY_FILE"
      [[ -n "$DONE_FILE" ]] && printf 'doneFile=%s\n' "$DONE_FILE"
      [[ -n "$LOG_FILE" ]] && printf 'logFile=%s\n' "$LOG_FILE"
      true
    } >"$tmp" && mv "$tmp" "$PROGRESS_FILE" || true
  fi
}

run_with_timeout() {
  local seconds="$1"
  shift

  if [[ "$seconds" =~ ^[0-9]+$ && "$seconds" -gt 0 ]] && command -v timeout >/dev/null 2>&1; then
    timeout --kill-after=5 "$seconds" "$@"
  else
    "$@"
  fi
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

if [[ -z "$OUTPUT_FILE" ]]; then
  mkdir -p "$OUTPUT_DIR"
  OUTPUT_FILE="$OUTPUT_DIR/${CAPTURED_AT//[:]/-}_unknown-build.json"
fi

mkdir -p "$(dirname "$OUTPUT_FILE")"

SUMMARY_FILE="${OUTPUT_FILE%.json}.summary.txt"
DONE_FILE="${OUTPUT_FILE}.done"
PROGRESS_FILE="${OUTPUT_FILE}.progress"

if [[ "$SSH_SAFE" == "1" && -z "$LOG_FILE" ]]; then
  LOG_FILE="${OUTPUT_FILE%.json}.log"
fi

if [[ -n "$LOG_FILE" ]]; then
  mkdir -p "$(dirname "$LOG_FILE")"
  echo "Benchmark report: $OUTPUT_FILE"
  echo "Benchmark summary: $SUMMARY_FILE"
  echo "Benchmark done marker: $DONE_FILE"
  echo "Benchmark progress: $PROGRESS_FILE"
  echo "Benchmark log: $LOG_FILE"
  exec >"$LOG_FILE" 2>&1
fi

phase "start"

api_get() {
  local path="$1"
  curl -fsS \
    --connect-timeout "$CURL_CONNECT_TIMEOUT" \
    --max-time "$CURL_MAX_TIME" \
    -H "authorization: Bearer $TOKEN" \
    "$BASE_URL$path"
}

probe_url() {
  local name="$1"
  local url="$2"
  local method="${3:-GET}"
  local body="$TMP_DIR/body_${name//[^a-zA-Z0-9]/_}"
  local code_time code time_total bytes preview

  if [[ "$method" == "POST_WHEP_DUMMY" ]]; then
    code_time=$(
      printf 'v=0\r\n' |
        curl -sS \
          --connect-timeout "$CURL_CONNECT_TIMEOUT" \
          --max-time "$CURL_MAX_TIME" \
          -o "$body" -w '%{http_code} %{time_total}' \
          -X POST -H "authorization: Bearer $TOKEN" \
          -H 'content-type: application/sdp' --data-binary @- "$url" || true
    )
  else
    code_time=$(
      curl -sS \
        --connect-timeout "$CURL_CONNECT_TIMEOUT" \
        --max-time "$CURL_MAX_TIME" \
        -o "$body" -w '%{http_code} %{time_total}' \
        -H "authorization: Bearer $TOKEN" "$url" || true
    )
  fi

  read -r code time_total <<<"$code_time"
  if [[ -f "$body" ]]; then
    bytes=$(wc -c <"$body")
    preview=$(LC_ALL=C head -c 180 "$body" 2>/dev/null | tr '\000-\037' ' ' || true)
  else
    bytes=0
    preview=""
  fi

  jq -n \
    --arg name "$name" \
    --arg url "$url" \
    --arg method "$method" \
    --arg code "${code:-0}" \
    --arg time "${time_total:-0}" \
    --arg preview "$preview" \
    --argjson bytes "$bytes" \
    '{
      name: $name,
      method: $method,
      url: $url,
      httpCode: ($code | tonumber? // 0),
      timeSeconds: ($time | tonumber? // null),
      bytes: $bytes,
      textPreview: $preview
    }'
}

status_sample() {
  local sample="$1"
  local captured raw reason
  captured=$(date -u '+%Y-%m-%dT%H:%M:%SZ')
  raw="$TMP_DIR/status_${sample}.json"

  if api_get "/api/system/status" >"$raw"; then
    if jq -e --arg capturedAt "$captured" --argjson sample "$sample" '{
        sample: $sample,
        capturedAt: $capturedAt,
        available: true,
        streams: .streams,
        memory: {
          memUsedPct: (.memory.usedBytes * 100 / .memory.totalBytes),
          serviceRssGB: (.memory.serviceTotalRssBytes / 1073741824),
          ingestNativeRssGB: (.memory.ingestNativeRssBytes / 1073741824)
        },
        retention: {
          status: .retention.status,
          totalMs: .retention.totalMs,
          archiveMs: .retention.archiveMs,
          deletePending: .retention.deleteQueue.pending,
          deleteFailures: .retention.deleteQueue.failures,
          indexPending: .retention.indexMutationQueue.pending,
          indexFailures: .retention.indexMutationQueue.failures
        }
      }' "$raw"; then
      return
    fi

    reason="api_status_parse_failed"
  else
    reason="api_status_failed"
  fi

  jq -n \
    --arg capturedAt "$captured" \
    --argjson sample "$sample" \
    --arg reason "$reason" \
    '{sample: $sample, capturedAt: $capturedAt, available: false, reason: $reason}'
}

retention_rpc_sample() {
  local sample="$1"
  local captured raw code release_bin="/opt/sesame-dvr/current/bin/sesame_dvr"

  captured=$(date -u '+%Y-%m-%dT%H:%M:%SZ')
  raw="$TMP_DIR/retention_rpc_${sample}.raw"

  if [[ ! -x "$release_bin" ]]; then
    jq -n \
      --arg capturedAt "$captured" \
      --argjson sample "$sample" \
      '{sample: $sample, capturedAt: $capturedAt, available: false, reason: "release_rpc_not_found"}'
    return
  fi

  # This runs inside the live BEAM VM and captures the planner/delete queue
  # state without depending on the HTTP status snapshot cache.
  code=$(cat <<ELIXIR
normalize = fn rec, value ->
  cond do
    is_map(value) ->
      value
      |> Enum.map(fn {key, item} ->
        key =
          cond do
            is_atom(key) -> Atom.to_string(key)
            is_binary(key) -> key
            true -> inspect(key)
          end

        {key, rec.(rec, item)}
      end)
      |> Map.new()

    is_list(value) ->
      Enum.map(value, &rec.(rec, &1))

    is_tuple(value) ->
      value
      |> Tuple.to_list()
      |> Enum.map(&rec.(rec, &1))

    value in [nil, true, false] ->
      value

    is_atom(value) ->
      Atom.to_string(value)

    true ->
      value
  end
end

process_info = fn name ->
  case Process.whereis(name) do
    pid when is_pid(pid) ->
      pid
      |> :erlang.process_info([
        :status,
        :current_function,
        :message_queue_len,
        :memory,
        :total_heap_size,
        :reductions
      ])
      |> Map.new()

    _other ->
      nil
  end
end

summarize_index_queue = fn stats ->
  shards = Map.get(stats, :shards, [])
  pending_values = Enum.map(shards, &Map.get(&1, :pending, 0))
  max_pending = if pending_values == [], do: 0, else: Enum.max(pending_values)

  stats
  |> Map.drop([:shards])
  |> Map.put(:shardsWithPending, Enum.count(pending_values, &(&1 > 0)))
  |> Map.put(:maxShardPending, max_pending)
  |> Map.put(:shardPendingTotal, Enum.sum(pending_values))
end

summarize_archive_index_queue = fn stats ->
  catalog_queue =
    case Map.get(stats, :catalogQueue) do
      catalog when is_map(catalog) -> Map.drop(catalog, [:shards])
      other -> other
    end

  stats
  |> Map.drop([:shards])
  |> Map.put(:catalogQueue, catalog_queue)
end

index_queue = SesameDvr.Retention.IndexMutationQueue.stats(5_000)
archive_index_queue = SesameDvr.Ingest.ArchiveIndexQueue.stats(5_000)

payload = %{
  sample: $sample,
  capturedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
  available: true,
  planner: SesameDvr.Retention.Scheduler.metrics(5_000),
  deleteQueue: SesameDvr.Retention.DeleteQueue.stats(5_000),
  cameraIndex: SesameDvr.Retention.Diagnostics.camera_index_totals(),
  archiveIndexQueue: summarize_archive_index_queue.(archive_index_queue),
  indexMutationQueue: summarize_index_queue.(index_queue),
  processes: %{
    scheduler: process_info.(SesameDvr.Retention.Scheduler),
    deleteQueue: process_info.(SesameDvr.Retention.DeleteQueue),
    indexMutationQueue: process_info.(SesameDvr.Retention.IndexMutationQueue)
  }
}

normalize.(normalize, payload)
|> Jason.encode!()
|> IO.puts()
ELIXIR
)

  if run_with_timeout "$RPC_TIMEOUT" "$release_bin" rpc "$code" </dev/null >"$raw" 2>&1; then
    tail -n 1 "$raw"
  else
    jq -n \
      --arg capturedAt "$captured" \
      --argjson sample "$sample" \
      --arg raw "$(LC_ALL=C tail -c 1000 "$raw" 2>/dev/null || true)" \
      '{sample: $sample, capturedAt: $capturedAt, available: false, reason: "rpc_failed", raw: $raw}'
  fi
}

collect_api_timings() {
  local out="$1"
  : >"$out"

  for round in $(seq 1 "$API_REPEATS"); do
    probe_url "api_status_round_$round" "$BASE_URL/api/system/status" >>"$out"
    probe_url "api_ingest_profile_round_$round" "$BASE_URL/api/system/ingest_profile" >>"$out"
    probe_url "api_history_round_$round" "$BASE_URL/api/system/history" >>"$out"
    probe_url "api_streams_round_$round" "$BASE_URL/api/streams" >>"$out"

    if [[ "$round" != "$API_REPEATS" ]]; then
      sleep "$API_SLEEP"
    fi
  done
}

collect_media_timings() {
  local out="$1"
  : >"$out"

  probe_url "live_hls" "$BASE_URL/$CAMERA/live.m3u8" >>"$out"
  probe_url "archive_hls" "$BASE_URL/$CAMERA/dvr.m3u8?start=$START_ISO&end=$END_ISO" >>"$out"
  probe_url "motion_map" "$BASE_URL/$CAMERA/motion_dvr_map.json?start=$START_ISO&end=$END_ISO" >>"$out"
  probe_url "motion_hls" "$BASE_URL/$CAMERA/motion_dvr.m3u8?start=$START_ISO&end=$END_ISO" >>"$out"
  probe_url "timelapse_hls" "$BASE_URL/$CAMERA/timelapse.m3u8?start=$START_ISO&end=$END_ISO" >>"$out"
  probe_url "archive_mp4" "$BASE_URL/$CAMERA/archive-$START_UNIX-$MP4_DURATION.mp4" >>"$out"
  probe_url "whep_dummy" "$BASE_URL/$CAMERA/whep/" "POST_WHEP_DUMMY" >>"$out"
}

collect_direct_lookup() {
  local out="$1"
  local raw="$TMP_DIR/direct_lookup.raw"
  local release_bin="/opt/sesame-dvr/current/bin/sesame_dvr"
  local camera_literal code rpc_rc reason available

  if [[ ! -x "$release_bin" ]]; then
    jq -n '{available: false, reason: "release_rpc_not_found", runs: []}' >"$out"
    return
  fi

  camera_literal=$(jq -Rn --arg value "$CAMERA" '$value')

  # The rpc command evaluates inside the already-running BEAM VM, so caller
  # environment variables are not visible there. Embed only JSON-escaped scalar
  # values into the evaluated snippet.
  code=$(cat <<ELIXIR
      config = SesameDvr.Config.Store.get()
      camera = $camera_literal
      from_unix = $START_UNIX
      to_unix = $END_UNIX
      repeats = $DIRECT_REPEATS
      status = SesameDvr.Storage.VolumeManager.snapshot(include_catalog_counts: false)
      opts = [
        status_snapshot: status,
        validate_loaded_placements: false,
        validate_loaded_segments: false,
        log_conflicts: false,
        direct_hour_index_lookup: true
      ]

      Enum.each(1..repeats, fn i ->
        {us, entries} = :timer.tc(fn ->
          SesameDvr.Storage.CatalogReader.entries_in_range(config, camera, from_unix, to_unix, opts)
        end)

        IO.puts("run=#{i} ms=#{Float.round(us / 1000, 1)} count=#{length(entries)}")
      end)
ELIXIR
)

  rpc_rc=0
  run_with_timeout "$DIRECT_TIMEOUT" "$release_bin" rpc "$code" </dev/null >"$raw" 2>&1 || rpc_rc=$?

  available=true
  reason=""
  if [[ "$rpc_rc" -ne 0 ]]; then
    available=false
    if [[ "$rpc_rc" == "124" || "$rpc_rc" == "137" ]]; then
      reason="rpc_timeout"
    else
      reason="rpc_failed"
    fi
  fi

  awk '
    BEGIN { print "["; first=1 }
    /^run=/ {
      run=""; ms=""; count="";
      for (i=1; i<=NF; i++) {
        split($i, kv, "=");
        if (kv[1] == "run") run=kv[2];
        if (kv[1] == "ms") ms=kv[2];
        if (kv[1] == "count") count=kv[2];
      }
      if (run != "") {
        if (!first) print ",";
        first=0;
        printf("{\"run\":%s,\"timeMs\":%s,\"count\":%s}", run, ms, count);
      }
    }
    END { print "]" }
  ' "$raw" >"$TMP_DIR/direct_runs.json"

  jq -n \
    --argjson available "$available" \
    --arg reason "$reason" \
    --rawfile raw "$raw" \
    --slurpfile runs "$TMP_DIR/direct_runs.json" \
    '{
      available: $available,
      reason: (if $available then null else $reason end),
      runs: $runs[0],
      raw: $raw
    }' >"$out"
}

collect_cpu() {
  local out="$1"
  local raw="$TMP_DIR/cpu.raw"
  local pid cpu_count avg host_pct sample_count cpu_timeout

  if ! command -v pidstat >/dev/null 2>&1; then
    jq -n '{available: false, reason: "pidstat_not_found"}' >"$out"
    return
  fi

  pid=$(pgrep -f '/opt/sesame-dvr/current/.*beam.smp|beam.smp' | head -1 || true)

  if [[ -z "$pid" ]]; then
    jq -n '{available: false, reason: "beam_pid_not_found"}' >"$out"
    return
  fi

  if [[ "$CPU_INTERVAL" =~ ^[0-9]+$ && "$CPU_SAMPLES" =~ ^[0-9]+$ ]]; then
    cpu_timeout=$((CPU_INTERVAL * CPU_SAMPLES + 15))
  else
    cpu_timeout=0
  fi

  run_with_timeout "$cpu_timeout" pidstat -h -p "$pid" "$CPU_INTERVAL" "$CPU_SAMPLES" >"$raw" || true
  cpu_count=$(nproc 2>/dev/null || echo 1)
  avg=$(awk -v pid="$pid" '$3 == pid {sum += $8; n += 1} END {if (n > 0) printf "%.3f", sum / n; else printf "0"}' "$raw")
  sample_count=$(awk -v pid="$pid" '$3 == pid {n += 1} END {print n + 0}' "$raw")
  host_pct=$(awk -v avg="$avg" -v cpu="$cpu_count" 'BEGIN {if (cpu > 0) printf "%.3f", avg / cpu; else printf "0"}')

  jq -n \
    --arg pid "$pid" \
    --arg cpuCount "$cpu_count" \
    --arg avg "$avg" \
    --arg hostPct "$host_pct" \
    --arg samples "$sample_count" \
    --arg interval "$CPU_INTERVAL" \
    --rawfile raw "$raw" \
    '{
      available: true,
      pid: ($pid | tonumber),
      cpuCount: ($cpuCount | tonumber),
      samples: ($samples | tonumber),
      intervalSeconds: ($interval | tonumber),
      processCpuPercentAvg: ($avg | tonumber),
      hostCpuPercentAvg: ($hostPct | tonumber),
      raw: $raw
    }' >"$out"
}

phase "version"
if api_get "/api/system/version" | jq -e '.version' >"$TMP_DIR/version.json"; then
  :
else
  jq -n '{buildId: null, commitSha: null, unavailable: true, reason: "api_version_failed"}' >"$TMP_DIR/version.json"
fi

HOSTNAME_VALUE=$(hostname -f 2>/dev/null || hostname 2>/dev/null || echo "unknown")

echo "Benchmark report target: $OUTPUT_FILE"
echo "Benchmark summary target: $SUMMARY_FILE"
echo "Benchmark done marker: $DONE_FILE"
echo "Benchmark progress target: $PROGRESS_FILE"

phase "status samples"
: >"$TMP_DIR/status.jsonl"
if [[ "$RUN_RETENTION" == "1" ]]; then
  : >"$TMP_DIR/retention_rpc.jsonl"
fi

for sample in $(seq 1 "$STATUS_SAMPLES"); do
  phase "status sample $sample/$STATUS_SAMPLES"
  status_sample "$sample" >>"$TMP_DIR/status.jsonl"

  if [[ "$RUN_RETENTION" == "1" ]]; then
    phase "retention rpc sample $sample/$STATUS_SAMPLES"
    retention_rpc_sample "$sample" >>"$TMP_DIR/retention_rpc.jsonl"
  fi

  if [[ "$sample" != "$STATUS_SAMPLES" ]]; then
    phase "sleep before status sample $((sample + 1))/$STATUS_SAMPLES"
    sleep "$STATUS_INTERVAL"
  fi
done
phase "status json"
jq -s . "$TMP_DIR/status.jsonl" >"$TMP_DIR/status.json"

if [[ "$RUN_RETENTION" == "1" ]]; then
  jq -s '{available: true, samples: .}' "$TMP_DIR/retention_rpc.jsonl" >"$TMP_DIR/retention_rpc.json"
else
  jq -n '{available: false, reason: "skipped", samples: []}' >"$TMP_DIR/retention_rpc.json"
fi

phase "api timings"
collect_api_timings "$TMP_DIR/api.jsonl"
jq -s . "$TMP_DIR/api.jsonl" >"$TMP_DIR/api.json"

if [[ "$RUN_MEDIA" == "1" ]]; then
  phase "media timings"
  collect_media_timings "$TMP_DIR/media.jsonl"
  jq -s . "$TMP_DIR/media.jsonl" >"$TMP_DIR/media.json"
else
  phase "media skipped"
  echo "[]" >"$TMP_DIR/media.json"
fi

if [[ "$RUN_DIRECT" == "1" ]]; then
  phase "direct lookup"
  collect_direct_lookup "$TMP_DIR/direct.json"
else
  phase "direct lookup skipped"
  jq -n '{available: false, reason: "skipped"}' >"$TMP_DIR/direct.json"
fi

if [[ "$RUN_CPU" == "1" ]]; then
  phase "cpu sampling"
  collect_cpu "$TMP_DIR/cpu.json"
else
  phase "cpu sampling skipped"
  jq -n '{available: false, reason: "skipped"}' >"$TMP_DIR/cpu.json"
fi

phase "write report"
jq -n \
  --arg schema "sesame-dvr-build-benchmark-v1" \
  --arg capturedAt "$CAPTURED_AT" \
  --arg baseUrl "$BASE_URL" \
  --arg hostname "$HOSTNAME_VALUE" \
  --arg camera "$CAMERA" \
  --arg startIso "$START_ISO" \
  --arg endIso "$END_ISO" \
  --arg startUnix "$START_UNIX" \
  --arg endUnix "$END_UNIX" \
  --slurpfile version "$TMP_DIR/version.json" \
  --slurpfile status "$TMP_DIR/status.json" \
  --slurpfile retention "$TMP_DIR/retention_rpc.json" \
  --slurpfile api "$TMP_DIR/api.json" \
  --slurpfile media "$TMP_DIR/media.json" \
  --slurpfile direct "$TMP_DIR/direct.json" \
  --slurpfile cpu "$TMP_DIR/cpu.json" \
  '{
    schema: $schema,
    capturedAt: $capturedAt,
    target: {
      hostname: $hostname,
      baseUrl: $baseUrl,
      camera: $camera,
      archiveRange: {
        startIso: $startIso,
        endIso: $endIso,
        startUnix: ($startUnix | tonumber),
        endUnix: ($endUnix | tonumber)
      }
    },
    version: $version[0],
    statusSamples: $status[0],
    retentionRpc: $retention[0],
    apiTimings: $api[0],
    mediaTimings: $media[0],
    directArchiveLookup: $direct[0],
    cpu: $cpu[0],
    summary: {
      buildId: $version[0].buildId,
      commitSha: $version[0].commitSha,
      finalStreams: ($status[0][-1].streams // null),
      finalMemory: ($status[0][-1].memory // null),
      finalRetention: ($status[0][-1].retention // null),
      finalRetentionRpc: (($retention[0].samples // [])[-1] // null),
      retentionDeletePendingMax: ([($retention[0].samples // [])[]? | .deleteQueue.pending? // empty] | max // null),
      retentionDeleteFailuresMax: ([($retention[0].samples // [])[]? | .deleteQueue.failures? // empty] | max // null),
      retentionPlannerTotalMsMax: ([($retention[0].samples // [])[]? | .planner.totalMs? // empty] | max // null),
      retentionPlannerArchiveMsMax: ([($retention[0].samples // [])[]? | .planner.archiveMs? // empty] | max // null),
      retentionDeleteBytesDelta: (
        [($retention[0].samples // [])[]? | .deleteQueue.deletedBytes? // empty] as $values |
        if ($values | length) > 1 then ($values[-1] - $values[0]) else null end
      ),
      retentionDeleteFilesDelta: (
        [($retention[0].samples // [])[]? | .deleteQueue.deletedFiles? // empty] as $values |
        if ($values | length) > 1 then ($values[-1] - $values[0]) else null end
      ),
      retentionDeleteDirsDelta: (
        [($retention[0].samples // [])[]? | .deleteQueue.deletedDirs? // empty] as $values |
        if ($values | length) > 1 then ($values[-1] - $values[0]) else null end
      ),
      retentionDeleteMissingFilesDelta: (
        [($retention[0].samples // [])[]? | .deleteQueue.missingFiles? // empty] as $values |
        if ($values | length) > 1 then ($values[-1] - $values[0]) else null end
      ),
      retentionDeleteMissingDirsDelta: (
        [($retention[0].samples // [])[]? | .deleteQueue.missingDirs? // empty] as $values |
        if ($values | length) > 1 then ($values[-1] - $values[0]) else null end
      ),
      retentionDeleteSkippedCompletedDelta: (
        [($retention[0].samples // [])[]? | .deleteQueue.skippedCompleted? // empty] as $values |
        if ($values | length) > 1 then ($values[-1] - $values[0]) else null end
      ),
      retentionDeleteCompletedCacheSizeMax: (
        [($retention[0].samples // [])[]? | .deleteQueue.completedCacheSize? // empty] as $values |
        if ($values | length) > 0 then ($values | max) else null end
      ),
      retentionDeleteStatsStaleCount: (
        [($retention[0].samples // [])[]? | select(.deleteQueue.stale == true)] | length
      ),
      retentionDeleteStatsErrorCount: (
        [($retention[0].samples // [])[]? | select(.deleteQueue.error? != null)] | length
      ),
      retentionDeleteMissingDirIndexEnqueuesDelta: (
        [($retention[0].samples // [])[]? | .deleteQueue.missingDirIndexEnqueues? // empty] as $values |
        if ($values | length) > 1 then ($values[-1] - $values[0]) else null end
      ),
      retentionDeleteMissingDirIndexErrorsDelta: (
        [($retention[0].samples // [])[]? | .deleteQueue.missingDirIndexErrors? // empty] as $values |
        if ($values | length) > 1 then ($values[-1] - $values[0]) else null end
      ),
      retentionDeleteMissingDirIndexSkippedDelta: (
        [($retention[0].samples // [])[]? | .deleteQueue.missingDirIndexSkipped? // empty] as $values |
        if ($values | length) > 1 then ($values[-1] - $values[0]) else null end
      ),
      retentionIndexAddedHoursDelta: (
        [($retention[0].samples // [])[]? | .indexMutationQueue.addedHours? // empty] as $values |
        if ($values | length) > 1 then ($values[-1] - $values[0]) else null end
      ),
      retentionIndexUpdatedHoursDelta: (
        [($retention[0].samples // [])[]? | .indexMutationQueue.updatedHours? // empty] as $values |
        if ($values | length) > 1 then ($values[-1] - $values[0]) else null end
      ),
      retentionIndexDeletedHoursDelta: (
        [($retention[0].samples // [])[]? | .indexMutationQueue.deletedHours? // empty] as $values |
        if ($values | length) > 1 then ($values[-1] - $values[0]) else null end
      ),
      retentionIndexNetHoursDelta: (
        [($retention[0].samples // [])[]? | .indexMutationQueue.netHoursDelta? // empty] as $values |
        if ($values | length) > 1 then ($values[-1] - $values[0]) else null end
      ),
      archiveCatalogAddedHoursDelta: (
        [($retention[0].samples // [])[]? | .archiveIndexQueue.catalogAddedHours? // empty] as $values |
        if ($values | length) > 1 then ($values[-1] - $values[0]) else null end
      ),
      archiveCatalogUpdatedHoursDelta: (
        [($retention[0].samples // [])[]? | .archiveIndexQueue.catalogUpdatedHours? // empty] as $values |
        if ($values | length) > 1 then ($values[-1] - $values[0]) else null end
      ),
      archiveCatalogUpsertedHoursDelta: (
        [($retention[0].samples // [])[]? | .archiveIndexQueue.catalogUpsertedHours? // empty] as $values |
        if ($values | length) > 1 then ($values[-1] - $values[0]) else null end
      ),
      retentionCameraIndexTotalHoursFinal: (
        [($retention[0].samples // [])[]? | .cameraIndex.totalHours? // empty] as $values |
        if ($values | length) > 0 then $values[-1] else null end
      ),
      retentionCameraIndexTotalHoursDelta: (
        [($retention[0].samples // [])[]? | .cameraIndex.totalHours? // empty] as $values |
        if ($values | length) > 1 then ($values[-1] - $values[0]) else null end
      ),
      maxApiSeconds: ([$api[0][]?.timeSeconds] | max // null),
      maxMediaSeconds: ([$media[0][]?.timeSeconds] | max // null),
      directLookupAvgMs: (
        if ($direct[0].runs // [] | length) > 0 then
          (($direct[0].runs | map(.timeMs) | add) / ($direct[0].runs | length))
        else null end
      ),
      hostCpuPercentAvg: ($cpu[0].hostCpuPercentAvg // null)
    }
  }' >"$OUTPUT_FILE"

phase "write summary"
echo "Benchmark report: $OUTPUT_FILE"
echo "Benchmark summary: $SUMMARY_FILE"
jq -r '
  .summary as $s |
  [
    "buildId=\($s.buildId)",
    "commit=\($s.commitSha)",
    "streams=\($s.finalStreams.archiveWriting)/\($s.finalStreams.total) writing",
    "memPct=\($s.finalMemory.memUsedPct | tostring)",
    "nativeRSSGB=\($s.finalMemory.ingestNativeRssGB | tostring)",
    "retention=\($s.finalRetention.status) deleteFailures=\($s.finalRetention.deleteFailures) indexFailures=\($s.finalRetention.indexFailures)",
    "retentionRpcPendingMax=\($s.retentionDeletePendingMax)",
    "retentionRpcPlannerTotalMsMax=\($s.retentionPlannerTotalMsMax)",
    "retentionRpcDeleteBytesDelta=\($s.retentionDeleteBytesDelta)",
    "retentionRpcDeleteFilesDelta=\($s.retentionDeleteFilesDelta)",
    "retentionRpcDeleteDirsDelta=\($s.retentionDeleteDirsDelta)",
    "retentionRpcMissingFilesDelta=\($s.retentionDeleteMissingFilesDelta)",
    "retentionRpcMissingDirsDelta=\($s.retentionDeleteMissingDirsDelta)",
    "retentionRpcSkippedCompletedDelta=\($s.retentionDeleteSkippedCompletedDelta)",
    "retentionRpcCompletedCacheSizeMax=\($s.retentionDeleteCompletedCacheSizeMax)",
    "retentionRpcDeleteStatsStaleCount=\($s.retentionDeleteStatsStaleCount)",
    "retentionRpcDeleteStatsErrorCount=\($s.retentionDeleteStatsErrorCount)",
    "retentionRpcMissingDirIndexEnqueuesDelta=\($s.retentionDeleteMissingDirIndexEnqueuesDelta)",
    "retentionRpcMissingDirIndexErrorsDelta=\($s.retentionDeleteMissingDirIndexErrorsDelta)",
    "retentionRpcMissingDirIndexSkippedDelta=\($s.retentionDeleteMissingDirIndexSkippedDelta)",
    "retentionIndexAddedHoursDelta=\($s.retentionIndexAddedHoursDelta)",
    "retentionIndexUpdatedHoursDelta=\($s.retentionIndexUpdatedHoursDelta)",
    "retentionIndexDeletedHoursDelta=\($s.retentionIndexDeletedHoursDelta)",
    "retentionIndexNetHoursDelta=\($s.retentionIndexNetHoursDelta)",
    "archiveCatalogAddedHoursDelta=\($s.archiveCatalogAddedHoursDelta)",
    "archiveCatalogUpdatedHoursDelta=\($s.archiveCatalogUpdatedHoursDelta)",
    "archiveCatalogUpsertedHoursDelta=\($s.archiveCatalogUpsertedHoursDelta)",
    "retentionCameraIndexTotalHoursFinal=\($s.retentionCameraIndexTotalHoursFinal)",
    "retentionCameraIndexTotalHoursDelta=\($s.retentionCameraIndexTotalHoursDelta)",
    "maxApiSeconds=\($s.maxApiSeconds)",
    "maxMediaSeconds=\($s.maxMediaSeconds)",
    "directLookupAvgMs=\($s.directLookupAvgMs)",
    "hostCpuPercentAvg=\($s.hostCpuPercentAvg)"
  ] | .[]
' "$OUTPUT_FILE" | tee "$SUMMARY_FILE"
phase "done"
