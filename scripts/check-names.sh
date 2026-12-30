#!/usr/bin/env bash
# Fails when the name of the project the Rust core comes from, or of its owner, is anywhere but
# in the licence files.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
pattern="$(printf 'mat''ty|kar''yalabs|ary''ak')"
found=0
for place in rust Sources Tests scripts docs .agents .github README.md AGENTS.md CONTRIBUTING.md SECURITY.md CODE_OF_CONDUCT.md CHANGELOG.md Package.swift "$@"; do
  [[ -e "$place" ]] || continue
  if grep -rIniE "$pattern" "$place" --exclude-dir=target --exclude-dir=LICENSES --exclude-dir=Licenses | cut -c1-160; then found=1; fi
done
exit "$found"
