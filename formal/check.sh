#!/bin/sh
set -eu
FORMAL_DIR="$(cd "$(dirname "$0")" && pwd)"
if [ ! -x "$FORMAL_DIR/techtree/node_modules/.bin/everystate" ] && [ -z "${EVERYSTATE_BIN:-}" ]; then
  (cd "$FORMAL_DIR/techtree" && npm ci --ignore-scripts --no-audit --no-fund --loglevel=error)
fi
PYTHONDONTWRITEBYTECODE=1 python3 "$FORMAL_DIR/check_all.py" "$@"
