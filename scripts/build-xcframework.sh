#!/usr/bin/env bash
set -euo pipefail

# Wardrobe Atelier v2.0 — Rust -> UniFFI Swift -> macOS Static XCFramework Builder
# Usage:
#   ./scripts/build-xcframework.sh                 # Default: --arch arm64 (fast Apple Silicon)
#   ./scripts/build-xcframework.sh --arch arm64    # Apple Silicon only (aarch64-apple-darwin)
#   ./scripts/build-xcframework.sh --arch x86_64   # Intel Mac only (x86_64-apple-darwin)
#   ./scripts/build-xcframework.sh --universal     # Universal2 (arm64 + x86_64 via lipo)

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CORE_MANIFEST="$REPO_ROOT/atelier-core/Cargo.toml"
TARGET_DIR="$REPO_ROOT/atelier-core/target"
GENERATED_DIR="$REPO_ROOT/AtelierApp/Generated"
XCFRAMEWORK_OUT="$REPO_ROOT/AtelierApp/AtelierCore.xcframework"
STAGING_DIR="$TARGET_DIR/xcframework-staging"

MODE="arm64"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --universal)
      MODE="universal"
      shift
      ;;
    --arch)
      if [[ $# -lt 2 ]]; then
        echo "ERROR: --arch requires an argument (arm64 or x86_64)" >&2
        exit 1
      fi
      MODE="$2"
      shift 2
      ;;
    -h|--help)
      sed -n '3,9p' "${BASH_SOURCE[0]}"
      exit 0
      ;;
    *)
      echo "ERROR: Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

export MACOSX_DEPLOYMENT_TARGET="14.0"

ensure_rust_target() {
  local triple="$1"
  if command -v rustup >/dev/null 2>&1; then
    if ! rustup target list --installed | grep -qx "$triple"; then
      echo "==> Installing Rust target $triple..."
      rustup target add "$triple"
    fi
  fi
}

build_target() {
  local triple="$1"
  ensure_rust_target "$triple"
  echo "==> Building atelier-core (--release, target=$triple, MACOSX_DEPLOYMENT_TARGET=$MACOSX_DEPLOYMENT_TARGET)..."
  cargo build \
    --manifest-path "$CORE_MANIFEST" \
    -p atelier-core \
    --release \
    --target "$triple"
}

rm -rf "$STAGING_DIR"
mkdir -p "$STAGING_DIR/headers" "$STAGING_DIR/lib"

case "$MODE" in
  arm64|aarch64)
    build_target "aarch64-apple-darwin"
    DYLIB_PATH="$TARGET_DIR/aarch64-apple-darwin/release/libatelier_core.dylib"
    STATICLIB_PATH="$TARGET_DIR/aarch64-apple-darwin/release/libatelier_core.a"
    ;;
  x86_64)
    build_target "x86_64-apple-darwin"
    DYLIB_PATH="$TARGET_DIR/x86_64-apple-darwin/release/libatelier_core.dylib"
    STATICLIB_PATH="$TARGET_DIR/x86_64-apple-darwin/release/libatelier_core.a"
    ;;
  universal)
    build_target "aarch64-apple-darwin"
    build_target "x86_64-apple-darwin"
    DYLIB_PATH="$TARGET_DIR/aarch64-apple-darwin/release/libatelier_core.dylib"
    STATICLIB_PATH="$STAGING_DIR/lib/libatelier_core.a"
    echo "==> Combining arm64 + x86_64 static libraries via lipo..."
    lipo -create \
      "$TARGET_DIR/aarch64-apple-darwin/release/libatelier_core.a" \
      "$TARGET_DIR/x86_64-apple-darwin/release/libatelier_core.a" \
      -output "$STATICLIB_PATH"
    lipo -info "$STATICLIB_PATH"
    ;;
  *)
    echo "ERROR: Unsupported architecture mode '$MODE' (expected arm64, x86_64, or --universal)" >&2
    exit 1
    ;;
esac

if [[ ! -f "$DYLIB_PATH" ]]; then
  echo "ERROR: Expected cdylib not found at $DYLIB_PATH" >&2
  exit 1
fi
if [[ ! -f "$STATICLIB_PATH" ]]; then
  echo "ERROR: Expected staticlib not found at $STATICLIB_PATH" >&2
  exit 1
fi

echo "==> Generating UniFFI Swift bindings into $GENERATED_DIR..."
rm -rf "$GENERATED_DIR"
mkdir -p "$GENERATED_DIR"

(
  cd "$REPO_ROOT/atelier-core"
  cargo run --release -p uniffi-bindgen -- \
    generate \
    --library "$DYLIB_PATH" \
    --language swift \
    --no-format \
    --out-dir "$GENERATED_DIR"
)

if [[ ! -f "$GENERATED_DIR/AtelierCore.swift" ]]; then
  echo "ERROR: UniFFI failed to generate $GENERATED_DIR/AtelierCore.swift" >&2
  exit 1
fi

echo "==> Staging C FFI header and module.modulemap..."
cp "$GENERATED_DIR/atelier_coreFFI.h" "$STAGING_DIR/headers/atelier_coreFFI.h"
cp "$GENERATED_DIR/atelier_coreFFI.modulemap" "$STAGING_DIR/headers/module.modulemap"

# Keep ONLY AtelierCore.swift in AtelierApp/Generated (never leave duplicate .h/.modulemap outside XCFramework)
rm -f "$GENERATED_DIR/atelier_coreFFI.h" "$GENERATED_DIR/atelier_coreFFI.modulemap"

echo "==> Packaging AtelierCore.xcframework..."
rm -rf "$XCFRAMEWORK_OUT"
xcodebuild -create-xcframework \
  -library "$STATICLIB_PATH" \
  -headers "$STAGING_DIR/headers" \
  -output "$XCFRAMEWORK_OUT"

echo "==> AtelierCore.xcframework ready:"
ls -lh "$STATICLIB_PATH" "$GENERATED_DIR/AtelierCore.swift"
du -sh "$XCFRAMEWORK_OUT"
