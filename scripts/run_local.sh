#!/usr/bin/env bash
# Builds, signs and opens the app. Usage: run_local.sh [debug|release] [arguments for the app]
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIGURATION="${1:-debug}"
[[ "$#" -gt 0 ]] && shift
COUNTER="$ROOT/.build/local-build-number"
mkdir -p "$ROOT/.build"
NUMBER="$(( $(cat "$COUNTER" 2>/dev/null || echo 0) + 1 ))"
echo "$NUMBER" > "$COUNTER"
BUNDLE="$ROOT/dist/Matter Moka.app"
"$ROOT/scripts/make-bundle.sh" "$BUNDLE" "$CONFIGURATION" "$(cat "$ROOT/VERSION")" "$NUMBER"
open -n "$BUNDLE" --args "$@"
