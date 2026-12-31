#!/bin/bash
# Runs the headless rules/physics acceptance tests (spec section 12).
set -e
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
cd "$(dirname "$0")/../Packages/FruitStackCore"
swift test -c release
