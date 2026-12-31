#!/bin/bash
# Builds the Fruit Stack installer disk image.
#
#   Tools/dmg/make-dmg.sh [path/to/Fruit Stack.app] [output.dmg]
#
# Defaults: the Release app in build/DerivedData (or $BUILT_PRODUCTS_DIR when run from Xcode),
# output to build/dmg/Fruit Stack <version>.dmg. The window layout comes from settings.py and
# background.tiff (regenerate with Tools/dmg/make-background.sh).
#
# Optional distribution signing (needs an Apple Developer ID):
#   SIGN_IDENTITY="Developer ID Application: Name (TEAMID)"  sign the app and the disk image
#   NOTARY_PROFILE=<keychain profile>  also notarize and staple (see `xcrun notarytool store-credentials`)
# Without these the app keeps Xcode's ad-hoc signature: fine on this Mac, but other Macs
# will block it after download until it is signed and notarized.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DMG_DIR="$ROOT/Tools/dmg"
PRODUCTS="${BUILT_PRODUCTS_DIR:-$ROOT/build/DerivedData/Build/Products/Release}"
APP="${1:-$PRODUCTS/Fruit Stack.app}"

if [ ! -d "$APP" ]; then
    echo "error: app not found at $APP (build the Release configuration first)" >&2
    exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist" 2>/dev/null || echo 1.0)"
OUT="${2:-$ROOT/build/dmg/Fruit Stack $VERSION.dmg}"

# dmgbuild writes the Finder window layout (.DS_Store) directly, so no Finder scripting is needed.
VENV="$DMG_DIR/.venv"
if [ ! -x "$VENV/bin/dmgbuild" ]; then
    echo "Setting up dmgbuild in $VENV"
    PY="$(command -v python3 || echo /usr/bin/python3)"
    "$PY" -m venv "$VENV"
    "$VENV/bin/pip" install --quiet --disable-pip-version-check -r "$DMG_DIR/requirements.txt"
fi

if [ -n "${SIGN_IDENTITY:-}" ]; then
    echo "Signing app with $SIGN_IDENTITY"
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
    codesign --verify --strict "$APP"
fi

ICON="$APP/Contents/Resources/AppIcon.icns"
mkdir -p "$(dirname "$OUT")"
rm -f "$OUT"

"$VENV/bin/dmgbuild" \
    -s "$DMG_DIR/settings.py" \
    -D app="$APP" \
    -D background="$DMG_DIR/background.tiff" \
    -D icon="$ICON" \
    "Fruit Stack" "$OUT"

hdiutil verify -quiet "$OUT"

if [ -n "${SIGN_IDENTITY:-}" ]; then
    codesign --force --timestamp --sign "$SIGN_IDENTITY" "$OUT"
    if [ -n "${NOTARY_PROFILE:-}" ]; then
        echo "Notarizing (this can take a few minutes)"
        xcrun notarytool submit "$OUT" --keychain-profile "$NOTARY_PROFILE" --wait
        xcrun stapler staple "$OUT"
    fi
fi
# Give the .dmg file itself the game icon (last, so signing/stapling can't drop it).
# Stored as a Finder custom icon: kept on this Mac, in zip archives and AirDrop, but most
# web downloads strip it (the mounted volume still shows the icon via .VolumeIcon.icns).
osascript -l JavaScript - "$ICON" "$OUT" <<'JXA'
ObjC.import('AppKit');
function run(argv) {
    const image = $.NSImage.alloc.initWithContentsOfFile(argv[0]);
    if (image.isNil()) throw new Error('could not load icon ' + argv[0]);
    if (!$.NSWorkspace.sharedWorkspace.setIconForFileOptions(image, argv[1], 0)) throw new Error('could not set icon');
    // The image is rebuilt at the same path each time; make Finder refresh its cached icon.
    $.NSWorkspace.sharedWorkspace.noteFileSystemChanged(argv[1]);
}
JXA
echo "Created $OUT"
