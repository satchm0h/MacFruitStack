#!/bin/bash
# Launch the debug build with launch arguments, wait, and capture the window.
#   Tools/shot.sh <out.png> <wait-seconds> [app args...]
#   THEME_DIR=path/to/theme Tools/shot.sh <out.png> 6 -FSFill 40   # preview a theme folder
# Uses a scratch save folder (/tmp/fs-store) and mutes audio; set KEEP=1 to reuse the store.
set -e
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
# Window-ID lookup helper (CoreGraphics), built on first use.
WINID=/tmp/fruitstack-winid
[ -x "$WINID" ] || swiftc -O Tools/winid.swift -o "$WINID"
OUT=$1; WAIT=$2; shift 2
APP="build/DerivedData/Build/Products/Debug/Fruit Stack.app"
pkill -x "Fruit Stack" 2>/dev/null || true
sleep 0.5
[ -z "$KEEP" ] && rm -rf /tmp/fs-store
EXTRA=""
if [ -n "${THEME_DIR:-}" ]; then
    NAME="$(basename "$THEME_DIR")"
    mkdir -p /tmp/fs-store/Themes
    rm -rf "/tmp/fs-store/Themes/$NAME"
    cp -R "$THEME_DIR" "/tmp/fs-store/Themes/$NAME"
    EXTRA="user:$NAME"
fi
if [ -n "$EXTRA" ]; then
    open -n "$APP" --args -FSStore /tmp/fs-store -FSMute YES -FSTheme "$EXTRA" "$@"
else
    open -n "$APP" --args -FSStore /tmp/fs-store -FSMute YES "$@"
fi
sleep "$WAIT"
WID=$("$WINID" | awk '$5>200{print $1; exit}')
screencapture -x -o -l "$WID" "$OUT"
sips -Z 1600 "$OUT" --out "$OUT" >/dev/null
echo "$OUT"
