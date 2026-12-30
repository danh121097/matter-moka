#!/usr/bin/env bash
# Every check: names, licences, Rust lints and tests, Swift tests. Prints the full log of what failed.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOGS="$(mktemp -d)"
trap 'rm -r "$LOGS"' EXIT

run_names() { "$ROOT/scripts/check-names.sh"; }
# What is compiled in has its licence in the app.
run_licences() { "$ROOT/scripts/licences.py" --check; }
run_rust() { cd "$ROOT/rust" && cargo clippy -q -p chat-bridge --all-targets -- -D warnings && cargo test -q --workspace --lib --bins --tests; }
# The Swift tests link the core, so it is built first.
run_swift() { "$ROOT/scripts/build-core.sh" && swift test --package-path "$ROOT" --explicit-target-dependency-import-check error; }

CHECKS=(names licences rust swift)
PIDS=()
for check in "${CHECKS[@]}"; do
  "run_$check" >"$LOGS/$check" 2>&1 &
  PIDS+=("$!")
done
STATUS=0
for index in "${!CHECKS[@]}"; do
  if wait "${PIDS[$index]}"; then
    printf 'PASS %s\n' "${CHECKS[$index]}"
  else
    STATUS=1
    printf 'FAIL %s\n' "${CHECKS[$index]}"
    cat "$LOGS/${CHECKS[$index]}"
  fi
done
exit "$STATUS"
