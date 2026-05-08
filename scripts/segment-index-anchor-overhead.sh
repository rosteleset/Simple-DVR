#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MIX_ENV="${MIX_ENV:-test}"

cd "$ROOT"
MIX_ENV="$MIX_ENV" mix run --no-start scripts/segment-index-anchor-overhead.exs "$@"
