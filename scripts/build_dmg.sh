#!/usr/bin/env bash
# Builds a release app and puts it into dist/MatterMoka-<version>.dmg.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="$(cat "$ROOT/VERSION")"
DMG="$ROOT/dist/MatterMoka-$VERSION.dmg"
# Put together in the folder that becomes the image, so that no second copy of the app stays on this Mac.
FOLDER="$(mktemp -d)"
trap 'rm -r "$FOLDER"' EXIT
mkdir -p "$ROOT/dist"
"$ROOT/scripts/make-bundle.sh" "$FOLDER/Matter Moka.app" release "$VERSION" "$VERSION"
ln -s /Applications "$FOLDER/Applications"
# Older diskutil versions lack image commands. Never retry a failed create with another tool.
if diskutil image create from --help 2>/dev/null | grep -F -- '--volumeName' >/dev/null; then
  diskutil image create from --volumeName "Matter Moka" --format UDZO "$FOLDER" "$DMG" >/dev/null
else
  hdiutil create -volname "Matter Moka" -srcfolder "$FOLDER" -ov -format UDZO "$DMG" >/dev/null
fi
hdiutil verify "$DMG" >/dev/null
echo "$DMG"
