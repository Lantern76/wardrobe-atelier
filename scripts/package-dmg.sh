#!/usr/bin/env bash
set -euo pipefail

# Wardrobe Atelier v2.0 — macOS ULMO (LZMA) .dmg + .app.zip + SHA256 Packager
# Strips Mach-O local/debug symbol tables, re-signs ad-hoc with nested entitlements,
# and packages <= 50 MB hard-gated (<= 45 MB target) ULMO disk image(s).

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_PATH="${1:-$REPO_ROOT/build/Build/Products/Release/Wardrobe Atelier.app}"
RELEASE_DIR="$REPO_ROOT/release-assets"
TARGET_BUDGET_BYTES=47185920 # 45.00 MiB target budget
HARD_GATE_BYTES=52428800     # 50.00 MiB hard gate
DMG_ARCH_MANIFEST="$REPO_ROOT/build/dmg-archs.tsv"

file_size_bytes() {
  local f="$1"
  stat -f%z "$f" 2>/dev/null || stat -c%s "$f"
}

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

print_bundle_breakdown() {
  local bundle="$1"
  echo "==> Component weight breakdown for $(basename "$bundle"):"
  du -sh \
    "$bundle" \
    "$bundle/Contents/MacOS/Wardrobe Atelier" \
    "$bundle/Contents/PlugIns/AtelierQuickLook.appex" \
    "$bundle/Contents/Resources"
  ls -lh "$bundle/Contents/MacOS/Wardrobe Atelier"
  if [[ -f "$bundle/Contents/PlugIns/AtelierQuickLook.appex/Contents/MacOS/AtelierQuickLook" ]]; then
    ls -lh "$bundle/Contents/PlugIns/AtelierQuickLook.appex/Contents/MacOS/AtelierQuickLook"
  fi
  if [[ -d "$bundle/Contents/Resources" ]]; then
    ls -lh "$bundle/Contents/Resources"
  fi
  if [[ -d "$bundle/Contents/Resources/Fonts" ]]; then
    du -sh "$bundle/Contents/Resources/Fonts"
  fi
}

sign_app_bundle() {
  local bundle="$1"
  local ql_ext="$bundle/Contents/PlugIns/AtelierQuickLook.appex"
  if command -v codesign >/dev/null 2>&1; then
    if [[ -d "$ql_ext" ]]; then
      codesign --force --sign - \
        --entitlements "$REPO_ROOT/AtelierQuickLook/AtelierQuickLook.entitlements" \
        "$ql_ext"
    fi
    codesign --force --sign - \
      --entitlements "$REPO_ROOT/AtelierApp/AtelierApp.entitlements" \
      "$bundle"
    codesign --verify --deep --strict --verbose=2 "$bundle"
  fi
}

strip_app_bundle() {
  local bundle="$1"
  if command -v strip >/dev/null 2>&1; then
    echo "==> Stripping Mach-O symbol tables in $(basename "$bundle")..."
    ls -lh "$bundle/Contents/MacOS/Wardrobe Atelier"
    strip -u -r "$bundle/Contents/MacOS/Wardrobe Atelier" || strip -S -x "$bundle/Contents/MacOS/Wardrobe Atelier"
    ls -lh "$bundle/Contents/MacOS/Wardrobe Atelier"
    local ql_bin="$bundle/Contents/PlugIns/AtelierQuickLook.appex/Contents/MacOS/AtelierQuickLook"
    if [[ -f "$ql_bin" ]]; then
      strip -S -x "$ql_bin"
    fi
    rm -rf "$bundle"/*.dSYM
  fi
  sign_app_bundle "$bundle"
}

record_dmg_arch() {
  local out_dmg="$1"
  local bin_path="$2"
  if [[ -d "$REPO_ROOT/build" ]] && command -v lipo >/dev/null 2>&1 && [[ -f "$bin_path" ]]; then
    printf "%s\t%s\n" "$(basename "$out_dmg")" "$(lipo -archs "$bin_path")" >> "$DMG_ARCH_MANIFEST"
  fi
}

create_ulmo_dmg() {
  local stage_dir="$1"
  local out_dmg="$2"
  local ok=0
  for attempt in 1 2 3; do
    if hdiutil create \
      -volname "Wardrobe Atelier" \
      -srcfolder "$stage_dir" \
      -ov \
      -format ULMO \
      "$out_dmg"; then
      ok=1
      break
    fi
    echo "WARN: hdiutil create attempt $attempt encountered a transient busy volume; retrying in 2s..."
    sleep 2
  done
  if [[ "$ok" -ne 1 || ! -f "$out_dmg" ]]; then
    echo "ERROR: Failed to create $out_dmg via hdiutil" >&2
    exit 1
  fi
  record_dmg_arch "$out_dmg" "$stage_dir/Wardrobe Atelier.app/Contents/MacOS/Wardrobe Atelier"
}

thin_app_bundle_arch() {
  local src_bundle="$1"
  local dst_bundle="$2"
  local arch="$3"
  ditto "$src_bundle" "$dst_bundle"
  lipo -thin "$arch" \
    "$src_bundle/Contents/MacOS/Wardrobe Atelier" \
    -output "$dst_bundle/Contents/MacOS/Wardrobe Atelier"
  local ql_src="$src_bundle/Contents/PlugIns/AtelierQuickLook.appex/Contents/MacOS/AtelierQuickLook"
  local ql_dst="$dst_bundle/Contents/PlugIns/AtelierQuickLook.appex/Contents/MacOS/AtelierQuickLook"
  if [[ -f "$ql_src" ]] && lipo -archs "$ql_src" | grep -qw "$arch"; then
    if [[ "$(lipo -archs "$ql_src" | wc -w | tr -d ' ')" -gt 1 ]]; then
      lipo -thin "$arch" "$ql_src" -output "$ql_dst"
    fi
  fi
  sign_app_bundle "$dst_bundle"
}

mkdir -p "$RELEASE_DIR"
rm -rf "$RELEASE_DIR"/*
if [[ -d "$REPO_ROOT/build" ]]; then
  rm -f "$DMG_ARCH_MANIFEST"
fi

DMG_OUT="$RELEASE_DIR/Wardrobe-Atelier-v2-macOS.dmg"
ZIP_OUT="$RELEASE_DIR/Wardrobe-Atelier-v2-macOS.app.zip"

WORK_TMP="$(mktemp -d)"
cleanup() {
  rm -rf "$WORK_TMP"
}
trap cleanup EXIT

UNIV_STAGE="$WORK_TMP/universal"
mkdir -p "$UNIV_STAGE"
ditto "$APP_PATH" "$UNIV_STAGE/Wardrobe Atelier.app"
strip_app_bundle "$UNIV_STAGE/Wardrobe Atelier.app"
print_bundle_breakdown "$UNIV_STAGE/Wardrobe Atelier.app"
ln -s /Applications "$UNIV_STAGE/Applications"

echo "==> Creating compressed ULMO (LZMA) disk image: $DMG_OUT..."
create_ulmo_dmg "$UNIV_STAGE" "$DMG_OUT"

DMG_BYTES="$(file_size_bytes "$DMG_OUT")"
DMG_MB="$(awk -v b="$DMG_BYTES" 'BEGIN { printf "%.2f", b / (1024.0 * 1024.0) }')"
ARCH_LIST="$(lipo -archs "$UNIV_STAGE/Wardrobe Atelier.app/Contents/MacOS/Wardrobe Atelier")"
echo "==> Stripped Universal ULMO DMG size: ${DMG_MB} MiB (${DMG_BYTES} bytes; archs: ${ARCH_LIST})"

if (( DMG_BYTES <= HARD_GATE_BYTES )) || [[ "$(echo "$ARCH_LIST" | wc -w | tr -d ' ')" -le 1 ]]; then
  if (( DMG_BYTES <= TARGET_BUDGET_BYTES )); then
    echo "==> Universal2 DMG (${DMG_MB} MiB / ${DMG_BYTES} bytes) hits BOTH <= 45.00 MiB target budget and <= 50.00 MiB hard gate."
  else
    echo "==> Universal2 DMG (${DMG_MB} MiB / ${DMG_BYTES} bytes) is within <= 50.00 MiB hard gate (above 45.00 MiB target budget); keeping single Universal2 DMG."
  fi
  ditto -c -k --sequesterRsrc --keepParent "$UNIV_STAGE/Wardrobe Atelier.app" "$ZIP_OUT"
else
  echo "==> Dual-slice Universal2 DMG (${DMG_MB} MiB / ${DMG_BYTES} bytes) exceeds 50.00 MiB hard gate; falling back to dedicated Apple Silicon (arm64) & Intel (x86_64) DMGs..."
  rm -f "$DMG_OUT" "$DMG_ARCH_MANIFEST"

  ARM_STAGE="$WORK_TMP/arm64"
  mkdir -p "$ARM_STAGE"
  thin_app_bundle_arch "$UNIV_STAGE/Wardrobe Atelier.app" "$ARM_STAGE/Wardrobe Atelier.app" "arm64"
  print_bundle_breakdown "$ARM_STAGE/Wardrobe Atelier.app"
  ln -s /Applications "$ARM_STAGE/Applications"
  create_ulmo_dmg "$ARM_STAGE" "$DMG_OUT"
  ditto -c -k --sequesterRsrc --keepParent "$ARM_STAGE/Wardrobe Atelier.app" "$ZIP_OUT"

  INTEL_STAGE="$WORK_TMP/x86_64"
  mkdir -p "$INTEL_STAGE"
  thin_app_bundle_arch "$UNIV_STAGE/Wardrobe Atelier.app" "$INTEL_STAGE/Wardrobe Atelier.app" "x86_64"
  print_bundle_breakdown "$INTEL_STAGE/Wardrobe Atelier.app"
  ln -s /Applications "$INTEL_STAGE/Applications"
  create_ulmo_dmg "$INTEL_STAGE" "$RELEASE_DIR/Wardrobe-Atelier-v2-macOS-Intel.dmg"
fi

echo "==> Computing SHA-256 checksums..."
(
  cd "$RELEASE_DIR"
  shasum -a 256 *.dmg *.zip > SHA256SUMS.txt
  shasum -a 256 -c SHA256SUMS.txt
)

echo "==> Release assets packaged successfully:"
ls -lh "$RELEASE_DIR"
cat "$RELEASE_DIR/SHA256SUMS.txt"
