#!/bin/bash
# Builds DeskJump and packages it as build/DeskJump.app.
# It is signed with an Apple Development certificate when there is one, so macOS keeps
# the Accessibility permission between builds. Without one it falls back to ad-hoc signing.
set -euo pipefail
cd "$(dirname "$0")"

APP="build/DeskJump.app"

echo "[build] compiling"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/DeskJump"

echo "[build] packaging $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/DeskJump"
cp Resources/Info.plist "$APP/Contents/Info.plist"

IDENTITY="$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')"
if [ -z "$IDENTITY" ]; then
  echo "[build] no Apple Development certificate found, using ad-hoc signing"
  IDENTITY="-"
fi
codesign --force --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
echo "[build] done"
