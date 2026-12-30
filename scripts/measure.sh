#!/usr/bin/env bash
# Measures a release build on 10,000 made-up messages: opening, memory, idle use, scrolling.
# MESSAGES=200 measures a channel as it usually is. Opens a window for half a minute; leave it in sight. The limits are in docs/development.md.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUNDLE="$ROOT/dist/Matter Moka.app"
[[ "${1:-}" == --no-build ]] || "$ROOT/scripts/make-bundle.sh" "$BUNDLE" release "$(cat "$ROOT/VERSION")" 0 >/dev/null
printf 'app size          %s\n' "$(du -sh "$BUNDLE" | cut -f1 | xargs)"
# As from the Finder: started from a shell, macOS may give the app no window.
RESULT="$(mktemp)"
COUNT="${MESSAGES:-10000}"
open -W -n -a "$BUNDLE" --stdout "$RESULT" --args --sample "$COUNT" --measure
cat "$RESULT"
rm "$RESULT"
