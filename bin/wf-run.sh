#!/usr/bin/env bash
# ~/.claude/bin is a link into the repo: the engine sits next to it there.
set -euo pipefail
ROOT="$(cd "$(dirname "$(realpath "$0")")/.." && pwd)"
exec node "$ROOT/engine/wf-run.mjs" "$@"
