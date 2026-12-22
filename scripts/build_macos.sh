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

echo "==> Cleaning extended attributes & deep-signing app bundle..."
xattr -cr "$STAGE_DIR/Agent Command.app" || true
if [ -n "${MACOS_DEVELOPER_ID:-}" ]; then
  codesign --force --deep --options runtime --timestamp --sign "$MACOS_DEVELOPER_ID" "$STAGE_DIR/Agent Command.app"
else
  codesign --force --deep --sign - "$STAGE_DIR/Agent Command.app"
fi
codesign --verify --deep --strict --verbose=2 "$STAGE_DIR/Agent Command.app"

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
hdiutil create -volname "Agent Command" \
  -srcfolder "$STAGE_DIR" \
  -ov -format UDZO \
  "$DMG_PATH"

rm -rf "$STAGE_DIR"
echo "==> Done!"
echo "    App: $APP_PATH"
echo "    DMG: $DMG_PATH"
