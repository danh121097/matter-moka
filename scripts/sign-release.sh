#!/usr/bin/env bash
# Sign a freshly built image only after checking the app that will be installed.
set -euo pipefail
if [[ $# -lt 2 || $# -gt 3 || ( $# == 3 && "$3" != --verify-only ) || ! -f "$1" || -L "$1" || "$1" != *.dmg || "$1" == -* || -z "$2" ]]; then
  echo "usage: $0 <disk image.dmg> <version> [--verify-only]" >&2
  exit 2
fi
DMG="$1" VERSION="$2"
IDENTITY="$(security find-identity -v -p codesigning | awk '/ "Matter Moka Signing"[[:space:]]*$/ {print $2}')"
if [[ ! "$IDENTITY" =~ ^[[:xdigit:]]{40}$ ]]; then
  echo 'Expected exactly one valid Matter Moka Signing identity.' >&2
  exit 1
fi
# The local build allows ad hoc signatures. A release must use this certificate.
REQUIREMENT="=certificate leaf = H\"$IDENTITY\""

detach_image() {
  local status="$1" attempt
  trap - EXIT
  trap '[[ "$status" -ne 0 ]] || status=1' HUP INT TERM
  for attempt in 1 2 3; do
    if "${DETACH[@]}" "$MOUNT" >/dev/null; then
      trap - HUP INT TERM
      if [[ -d "$MOUNT" ]] && ! rmdir "$MOUNT"; then
        [[ "$status" -ne 0 ]] || status=1
      fi
      return "$status"
    fi
  done
  # An unsuccessful attach can leave either an empty directory or a mounted volume.
  rmdir "$MOUNT" 2>/dev/null || echo "Could not detach disk image at $MOUNT" >&2
  [[ "$status" -ne 0 ]] || status=1
  return "$status"
}

check_app() {
  local -a attach
  if diskutil image attach --help 2>/dev/null | grep -F -- '--mountPoint' >/dev/null; then
    attach=(diskutil image attach --readOnly --mountOptions nobrowse --mountPoint)
    DETACH=(diskutil eject)
  else
    attach=(hdiutil attach -readonly -nobrowse -noautoopen -mountpoint)
    DETACH=(hdiutil detach)
  fi
  MOUNT="$(mktemp -d "${TMPDIR:-/tmp}/matter-moka-check.XXXXXX")"
  # The mount may exist before attach returns, even on error or interruption.
  trap 'detach_image "$?"' EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM
  "${attach[@]}" "$MOUNT" "$DMG" >/dev/null

  APP="$MOUNT/Matter Moka.app"
  INFO="$APP/Contents/Info.plist"
  if [[ ! -d "$APP" || -L "$APP" || -L "$APP/Contents" || ! -f "$INFO" || -L "$INFO" ]]; then
    echo 'Missing or linked Matter Moka app in the disk image.' >&2
    exit 1
  fi
  codesign --verify --strict -R "$REQUIREMENT" "$APP"
  if [[ "$(plutil -extract CFBundleIdentifier raw -o - "$INFO")" != com.harrynguyen.matter-moka ]]; then
    echo 'Unexpected bundle identifier in the packaged app.' >&2
    exit 1
  fi
  for key in CFBundleShortVersionString CFBundleVersion; do
    if [[ "$(plutil -extract "$key" raw -o - "$INFO")" != "$VERSION" ]]; then
      echo "Unexpected $key in the packaged app." >&2
      exit 1
    fi
  done
  detach_image 0
}

check_app
if [[ ${3:-} != --verify-only ]]; then
  codesign --sign "$IDENTITY" --timestamp=none "$DMG"
fi
codesign --verify --strict -R "$REQUIREMENT" "$DMG"
hdiutil verify "$DMG" >/dev/null
