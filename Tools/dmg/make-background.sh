#!/bin/bash
# Re-renders the installer window background (1x + 2x) into background.tiff.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
cd "$ROOT/Packages/FruitStackArt"
swift build -c release --product art-export
.build/release/art-export dmg-background "$ROOT/Tools/dmg" "$ROOT/FruitStack/Resources/Themes/neon-grid"
cd "$ROOT/Tools/dmg"
tiffutil -cathidpicheck background.png background@2x.png -out background.tiff
rm background.png background@2x.png
echo "Wrote $ROOT/Tools/dmg/background.tiff"
