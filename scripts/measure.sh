#!/usr/bin/env bash
# Measures a release build on 10,000 made-up messages: opening, memory, idle use, scrolling.
# MESSAGES=200 measures a channel as it usually is. Leave the window visible and the screen awake. The limits are in docs/development.md.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUNDLE="$ROOT/dist/Matter Moka.app"
[[ "${1:-}" == --no-build ]] || "$ROOT/scripts/make-bundle.sh" "$BUNDLE" release "$(cat "$ROOT/VERSION")" 0 >/dev/null
printf 'app size          %s\n' "$(du -sh "$BUNDLE" | cut -f1 | xargs)"
# As from the Finder: started from a shell, macOS may give the app no window.
RESULT="$(mktemp)"
trap 'rm -f "$RESULT"' EXIT
COUNT="${MESSAGES:-10000}"
open -W -n -a "$BUNDLE" --stdout "$RESULT" --args --sample "$COUNT" --measure
cat "$RESULT"
# open -W can succeed even when the measured process failed.
for phase in "thread opens" "thread closes" scrolling "display passes"; do
    grep -Eq "^$phase +[1-9][0-9]* frames " "$RESULT"
done
grep -Eq '^scroll CPU +[0-9]+ ms over [1-9][0-9]* frames' "$RESULT"
grep -Eq '^open again +[0-9]+ ms$' "$RESULT"
