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

APP_PATH="$ROOT_DIR/build/macos/Build/Products/Release/HQ AI Studio.app"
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
cp -R "$APP_PATH" "$STAGE_DIR/HQ AI Studio.app"
ln -s /Applications "$STAGE_DIR/Applications"

echo "==> Cleaning extended attributes & deep-signing app bundle..."
xattr -cr "$STAGE_DIR/HQ AI Studio.app" || true
if [ -n "${MACOS_DEVELOPER_ID:-}" ]; then
  codesign --force --deep --options runtime --timestamp --sign "$MACOS_DEVELOPER_ID" "$STAGE_DIR/HQ AI Studio.app"
else
  codesign --force --deep --sign - "$STAGE_DIR/HQ AI Studio.app"
fi
codesign --verify --deep --strict --verbose=2 "$STAGE_DIR/HQ AI Studio.app"

cat > "$STAGE_DIR/HuongDan-MoApp-macOS.txt" <<'EOF'
============================================================
  HƯỚNG DẪN CÀI ĐẶT & MỞ AGENT COMMAND LẦN ĐẦU TRÊN macOS
============================================================

1. Kéo "Agent Command.app" thả vào thư mục "Applications".

2. Khi mở lần đầu, nếu macOS hiển thị thông báo:
   "Apple không thể xác minh rằng Agent Command không chứa phần mềm độc hại..."
   (Do bản phát hành nội bộ chưa qua Apple Developer Program trả phí)

   Bạn chọn 1 trong 2 cách sau (chỉ cần làm 1 lần duy nhất):

   ► CÁCH 1 (Qua Cài đặt macOS - không cần dùng lệnh):
     - Bấm nút "Xong" (Done) trên hộp thoại cảnh báo (KHÔNG bấm Chuyển vào Thùng rác).
     - Mở: Cài đặt hệ thống (System Settings)
           → Quyền riêng tư & Bảo mật (Privacy & Security)
           → Cuộn xuống mục "Bảo mật" (Security)
           → Bấm nút "Vẫn mở" (Open Anyway) bên cạnh dòng Agent Command.
     - Xác nhận Touch ID hoặc mật khẩu máy Mac.

   ► CÁCH 2 (Nhanh 1 dòng trên Terminal):
     Mở ứng dụng Terminal và dán lệnh sau rồi nhấn Enter:

     xattr -dr com.apple.quarantine "/Applications/Agent Command.app" && open "/Applications/Agent Command.app"

============================================================
EOF

echo "==> Packaging DMG: $DMG_PATH"
hdiutil create -volname "HQ AI Studio" \
  -srcfolder "$STAGE_DIR" \
  -ov -format UDZO \
  "$DMG_PATH"

echo "==> Packaging Native macOS Setup (.pkg)..."
PKG_STAGE="$DIST_DIR/pkg_stage"
PKG_SCRIPTS="$DIST_DIR/pkg_scripts"
PKG_PATH="$DIST_DIR/AgentCommand-macOS.pkg"
PKG_VER="$(grep '^version:' "$ROOT_DIR/pubspec.yaml" | head -n1 | awk '{print $2}' | cut -d+ -f1)"
PKG_VER="${PKG_VER:-1.9.0}"

rm -rf "$PKG_STAGE" "$PKG_SCRIPTS" "$PKG_PATH"
mkdir -p "$PKG_STAGE/Applications" "$PKG_SCRIPTS"
cp -R "$STAGE_DIR/HQ AI Studio.app" "$PKG_STAGE/Applications/HQ AI Studio.app"

cat > "$PKG_SCRIPTS/postinstall" <<'POSTEOF'
#!/bin/sh
# Remove legacy app bundle name so Dock/Spotlight never launches stale v2.0.0 copy
if [ -d "/Applications/Agent Command.app" ]; then
  rm -rf "/Applications/Agent Command.app" 2>/dev/null || true
fi
xattr -cr "/Applications/HQ AI Studio.app" 2>/dev/null || true
codesign --force --deep --sign - "/Applications/HQ AI Studio.app" 2>/dev/null || true
CONSOLE_USER="$(stat -f "%Su" /dev/console 2>/dev/null || true)"
if [ -n "$CONSOLE_USER" ] && [ "$CONSOLE_USER" != "root" ] && [ "$CONSOLE_USER" != "loginwindow" ]; then
  USER_UID="$(id -u "$CONSOLE_USER" 2>/dev/null || true)"
  if [ -n "$USER_UID" ]; then
    launchctl asuser "$USER_UID" sudo -u "$CONSOLE_USER" open "/Applications/HQ AI Studio.app" >/dev/null 2>&1 || true
  fi
fi
exit 0
POSTEOF
chmod 755 "$PKG_SCRIPTS/postinstall"

COMPONENT_PKG="$DIST_DIR/agent-command-desktop-component.pkg"
rm -f "$COMPONENT_PKG"
pkgbuild \
  --root "$PKG_STAGE" \
  --scripts "$PKG_SCRIPTS" \
  --identifier "com.hoangquoc.agentcommand.desktop" \
  --version "$PKG_VER" \
  --install-location "/" \
  "$COMPONENT_PKG"

cat > "$PKG_SCRIPTS/distribution.xml" <<DISTEOF
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="1">
  <title>HQ AI Studio v${PKG_VER}</title>
  <options customize="never" require-scripts="false" hostArchitectures="arm64,x86_64"/>
  <choices-outline>
    <line choice="default">
      <line choice="com.hoangquoc.agentcommand.desktop"/>
    </line>
  </choices-outline>
  <choice id="default"/>
  <choice id="com.hoangquoc.agentcommand.desktop" visible="false">
    <pkg-ref id="com.hoangquoc.agentcommand.desktop"/>
  </choice>
  <pkg-ref id="com.hoangquoc.agentcommand.desktop" version="${PKG_VER}" onConclusion="none">agent-command-desktop-component.pkg</pkg-ref>
</installer-gui-script>
DISTEOF

productbuild \
  --distribution "$PKG_SCRIPTS/distribution.xml" \
  --package-path "$DIST_DIR" \
  "$PKG_PATH"

rm -rf "$STAGE_DIR" "$PKG_STAGE" "$PKG_SCRIPTS" "$COMPONENT_PKG"
echo "==> Done!"
echo "    App: $APP_PATH"
echo "    DMG: $DMG_PATH"
echo "    PKG: $PKG_PATH"
