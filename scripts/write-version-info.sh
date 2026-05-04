#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_PATH="${1:-$ROOT_DIR/priv/server-version.json}"

json_escape() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

git_value() {
  git -C "$ROOT_DIR" "$@" 2>/dev/null || true
}

commit_sha="${SESAME_DVR_VERSION_COMMIT_SHA:-${SIMPLE_DVR_VERSION_COMMIT_SHA:-$(git_value rev-parse HEAD)}}"
commit_short="${SESAME_DVR_VERSION_COMMIT:-${SIMPLE_DVR_VERSION_COMMIT:-$(git_value rev-parse --short=12 HEAD)}}"
commit_date="${SESAME_DVR_VERSION_COMMIT_DATE:-${SIMPLE_DVR_VERSION_COMMIT_DATE:-$(git_value show -s --format=%cI HEAD)}}"
branch="${SESAME_DVR_VERSION_BRANCH:-${SIMPLE_DVR_VERSION_BRANCH:-$(git_value rev-parse --abbrev-ref HEAD)}}"
generated_at="${SESAME_DVR_VERSION_GENERATED_AT:-${SIMPLE_DVR_VERSION_GENERATED_AT:-$(date -u '+%Y-%m-%dT%H:%M:%SZ')}}"

dirty="false"
if git -C "$ROOT_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  if ! git -C "$ROOT_DIR" diff --quiet --ignore-submodules -- 2>/dev/null ||
    ! git -C "$ROOT_DIR" diff --cached --quiet --ignore-submodules -- 2>/dev/null ||
    [ -n "$(git -C "$ROOT_DIR" ls-files --others --exclude-standard 2>/dev/null)" ]; then
    dirty="true"
  fi
fi

mkdir -p "$(dirname "$OUT_PATH")"

{
  printf '{\n'
  printf '  "commit": "%s",\n' "$(json_escape "$commit_short")"
  printf '  "commitSha": "%s",\n' "$(json_escape "$commit_sha")"
  printf '  "commitDate": "%s",\n' "$(json_escape "$commit_date")"
  printf '  "branch": "%s",\n' "$(json_escape "$branch")"
  printf '  "dirty": %s,\n' "$dirty"
  printf '  "generatedAt": "%s"\n' "$(json_escape "$generated_at")"
  printf '}\n'
} > "$OUT_PATH"

echo "Wrote server version info to $OUT_PATH"
