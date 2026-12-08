#!/usr/bin/env bash
set -euo pipefail

# Wardrobe Atelier v2.0 — macOS UDZO .dmg + .app.zip + SHA256 Packager

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_PATH="${1:-$REPO_ROOT/build/Build/Products/Release/Wardrobe Atelier.app}"
RELEASE_DIR="$REPO_ROOT/release-assets"

if [[ ! -d "$APP_PATH" ]]; then
  ALT_APP_PATH="$REPO_ROOT/AtelierApp/build/Build/Products/Release/Wardrobe Atelier.app"
  if [[ -d "$ALT_APP_PATH" ]]; then
    APP_PATH="$ALT_APP_PATH"
  else
    echo "ERROR: Built application bundle not found at '$APP_PATH'" >&2
    exit 1
  fi
fi

MACOS_BIN="$APP_PATH/Contents/MacOS/Wardrobe Atelier"
if [[ ! -x "$MACOS_BIN" ]]; then
  echo "ERROR: Main Mach-O executable missing or not executable at '$MACOS_BIN'" >&2
  exit 1
fi

echo "==> Inspecting built Wardrobe Atelier.app bundle..."
file "$MACOS_BIN"
if command -v lipo >/dev/null 2>&1; then
  lipo -info "$MACOS_BIN"
fi

# Verify bundled icon, offline variable fonts, and QuickLook extension inside .app bundle
for required_res in \
  "Contents/Resources/AppIcon.icns" \
  "Contents/Resources/Fonts/Newsreader-Variable.ttf" \
  "Contents/Resources/Fonts/PlusJakartaSans-Variable.ttf" \
  "Contents/Resources/Fonts/JetBrainsMono-Variable.ttf"; do
  if [[ ! -f "$APP_PATH/$required_res" ]]; then
    echo "ERROR: Missing required bundled resource '$required_res' inside '$APP_PATH'" >&2
    exit 1
  fi
done

if [[ ! -d "$APP_PATH/Contents/PlugIns/AtelierQuickLook.appex" ]]; then
  echo "ERROR: Missing embedded QuickLook extension 'Contents/PlugIns/AtelierQuickLook.appex' inside '$APP_PATH'" >&2
  exit 1
fi

if command -v codesign >/dev/null 2>&1; then
  echo "==> Verifying ad-hoc code signature..."
  codesign --verify --deep --strict --verbose=2 "$APP_PATH"
fi

mkdir -p "$RELEASE_DIR"
rm -rf "$RELEASE_DIR"/*

DMG_OUT="$RELEASE_DIR/Wardrobe-Atelier-v2-macOS.dmg"
ZIP_OUT="$RELEASE_DIR/Wardrobe-Atelier-v2-macOS.app.zip"

DMG_STAGE="$(mktemp -d)"
cleanup() {
  rm -rf "$DMG_STAGE"
}
trap cleanup EXIT

echo "==> Staging DMG contents..."
ditto "$APP_PATH" "$DMG_STAGE/Wardrobe Atelier.app"
ln -s /Applications "$DMG_STAGE/Applications"

echo "==> Creating compressed ULFO (LZFSE) disk image: $DMG_OUT..."
HDIUTIL_OK=0
for attempt in 1 2 3; do
  if hdiutil create \
    -volname "Wardrobe Atelier" \
    -srcfolder "$DMG_STAGE" \
    -ov \
    -format ULFO \
    "$DMG_OUT"; then
    HDIUTIL_OK=1
    break
  fi
  echo "WARN: hdiutil create attempt $attempt encountered a transient busy volume; retrying in 2s..."
  sleep 2
done

if [[ "$HDIUTIL_OK" -ne 1 || ! -f "$DMG_OUT" ]]; then
  echo "ERROR: Failed to create $DMG_OUT via hdiutil" >&2
  exit 1
fi

echo "==> Creating zipped .app archive: $ZIP_OUT..."
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ZIP_OUT"

echo "==> Computing SHA-256 checksums..."
(
  cd "$RELEASE_DIR"
  shasum -a 256 \
    "Wardrobe-Atelier-v2-macOS.dmg" \
    "Wardrobe-Atelier-v2-macOS.app.zip" \
    > SHA256SUMS.txt
  shasum -a 256 -c SHA256SUMS.txt
)

echo "==> Release assets packaged successfully:"
ls -lh "$RELEASE_DIR"
cat "$RELEASE_DIR/SHA256SUMS.txt"
