#!/bin/bash
# Launch the debug build with launch arguments, wait, and capture the window.
#   Tools/shot.sh <out.png> <wait-seconds> [app args...]
set -e
OUT=$1; WAIT=$2; shift 2
APP="build/DerivedData/Build/Products/Debug/Fruit Stack.app"
pkill -x "Fruit Stack" 2>/dev/null || true
sleep 0.5
[ -z "$KEEP" ] && rm -rf /tmp/fs-store
open -n "$APP" --args -FSStore /tmp/fs-store -FSMute YES "$@"
sleep "$WAIT"
WID=$(/tmp/winid | awk '$5>200{print $1; exit}')
screencapture -x -o -l "$WID" "$OUT"
sips -Z 1600 "$OUT" --out "$OUT" >/dev/null
echo "$OUT"
