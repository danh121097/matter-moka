#!/usr/bin/env bash
# Builds the core and the app, puts the bundle together and signs it.
set -euo pipefail
if [[ "$#" -ne 4 || ( "$2" != debug && "$2" != release ) ]]; then
  echo "usage: $0 <app bundle> <debug|release> <version> <build>" >&2
  exit 2
fi
BUNDLE="$1" CONFIGURATION="$2" VERSION="$3" BUILD="$4"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NAME="Matter Moka"
# The bundle ID and the signing identity stay: macOS ties the Keychain item and permissions to them.
BUNDLE_ID="com.harrynguyen.matter-moka"

"$ROOT/scripts/build-core.sh"
swift build --package-path "$ROOT" -c "$CONFIGURATION" --product MatterMoka
BINARIES="$(swift build --package-path "$ROOT" -c "$CONFIGURATION" --show-bin-path)"

[[ "$BUNDLE" == *.app ]] || { echo "Not an app bundle: $BUNDLE" >&2; exit 2; }
rm -r "$BUNDLE" 2>/dev/null || true
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources/Licenses"
cp "$BINARIES/MatterMoka" "$BUNDLE/Contents/MacOS/MatterMoka"
if [[ "$CONFIGURATION" == release ]]; then strip -x "$BUNDLE/Contents/MacOS/MatterMoka"; fi
cp "$ROOT/Sources/App/Resources/AppIcon.icns" "$BUNDLE/Contents/Resources/"
cp "$ROOT/rust/LICENSES/"* "$BUNDLE/Contents/Resources/Licenses/"
cat > "$BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>MatterMoka</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.social-networking</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Without the stable identity the app still runs, but macOS sees another app after each build and
# asks for the Keychain again.
IDENTITY="Matter Moka Signing"
if ! codesign --force --sign "$IDENTITY" --options runtime --timestamp=none "$BUNDLE" 2>/dev/null; then
  echo "note: signed for this Mac only; run scripts/create-signing-identity.sh once for a stable identity" >&2
  codesign --force --sign - --options runtime "$BUNDLE"
fi
codesign --verify --strict "$BUNDLE"
"$ROOT/scripts/check-names.sh" "$BUNDLE/Contents/Info.plist"
