#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

if ! command -v flutter >/dev/null 2>&1; then
  if [ -x "/Users/hoangquoc/Development/flutter/bin/flutter" ]; then
    export PATH="/Users/hoangquoc/Development/flutter/bin:$PATH"
  else
    echo "Lỗi: Không tìm thấy Flutter SDK trong PATH." >&2
    exit 1
  fi
fi

echo "==> Building Agent Command for macOS (Release)..."
flutter pub get
flutter build macos --release

APP_PATH="$ROOT_DIR/build/macos/Build/Products/Release/Agent Command.app"
if [ ! -d "$APP_PATH" ]; then
  APP_PATH="$(find "$ROOT_DIR/build/macos/Build/Products/Release" -maxdepth 1 -name '*.app' | head -n 1)"
fi

if [ -z "${APP_PATH:-}" ] || [ ! -d "$APP_PATH" ]; then
  echo "Lỗi: Không tìm thấy file .app sau khi build." >&2
  exit 1
fi

DIST_DIR="$ROOT_DIR/dist"
STAGE_DIR="$DIST_DIR/dmg_stage"
DMG_PATH="$DIST_DIR/AgentCommand-macOS.dmg"

rm -rf "$STAGE_DIR" "$DMG_PATH"
mkdir -p "$STAGE_DIR"
cp -R "$APP_PATH" "$STAGE_DIR/Agent Command.app"
ln -s /Applications "$STAGE_DIR/Applications"

echo "==> Packaging DMG: $DMG_PATH"
hdiutil create -volname "Agent Command" \
  -srcfolder "$STAGE_DIR" \
  -ov -format UDZO \
  "$DMG_PATH"

rm -rf "$STAGE_DIR"
echo "==> Done!"
echo "    App: $APP_PATH"
echo "    DMG: $DMG_PATH"
