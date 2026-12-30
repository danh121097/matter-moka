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
hdiutil create -volname "Matter Moka" -srcfolder "$FOLDER" -ov -format UDZO "$DMG" >/dev/null
hdiutil verify "$DMG" >/dev/null
echo "$DMG"
