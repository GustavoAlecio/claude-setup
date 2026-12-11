#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
bash setup.test.sh
bash ../app/test/fixtures/gen.sh --check
if [ ! -d ../engine/node_modules ]; then
  echo "rode: cd engine && npm ci" >&2
  exit 1
fi
node --test '../engine/test/*.test.mjs'
