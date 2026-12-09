#!/usr/bin/env bash
set -euo pipefail

# Wardrobe Atelier v2.0 — Architecture, Privacy & Binary Size Guardrail Verifier
# Enforces:
#   1. .dmg size <= 50 MB (52,428,800 bytes) HARD CI FAIL GATE (target <= 45 MB)
#   2. Zero bundled AI model weights (.safetensors, .gguf, .onnx, .mlx, .mlmodelc)
#   3. Zero telemetry / analytics / crash-reporting SDKs
#   4. Bundled offline SIL OFL variable fonts < 3.5 MB

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DMG_PATH="${1:-$REPO_ROOT/release-assets/Wardrobe-Atelier-v2-macOS.dmg}"
APP_PATH="${2:-$REPO_ROOT/build/Build/Products/Release/Wardrobe Atelier.app}"

HARD_LIMIT_BYTES=52428800   # 50.00 MiB HARD CI FAIL GATE
TARGET_LIMIT_BYTES=47185920 # 45.00 MiB target budget
FONTS_LIMIT_BYTES=3670016   # 3.50 MiB font directory budget

file_size_bytes() {
  local f="$1"
  stat -f%z "$f" 2>/dev/null || stat -c%s "$f"
}

echo "================================================================"
echo " Wardrobe Atelier v2.0 — Release Guardrail Verification"
echo "================================================================"

# ------------------------------------------------------------------------------
# 1. DMG Binary Size Discipline
# ------------------------------------------------------------------------------
if [[ ! -f "$DMG_PATH" ]]; then
  echo "FAIL [Guardrail 1]: Expected DMG not found at '$DMG_PATH'" >&2
  exit 1
fi

DMG_DIR="$(dirname "$DMG_PATH")"
for dmg_candidate in "$DMG_DIR"/*.dmg; do
  [[ -f "$dmg_candidate" ]] || continue
  CAND_NAME="$(basename "$dmg_candidate")"
  DMG_BYTES="$(file_size_bytes "$dmg_candidate")"
  DMG_MB="$(awk -v b="$DMG_BYTES" 'BEGIN { printf "%.2f", b / (1024.0 * 1024.0) }')"

  echo "[Guardrail 1] ${CAND_NAME} Size: ${DMG_MB} MB (${DMG_BYTES} bytes) | Target: <= 45.00 MB | Hard Gate: <= 50.00 MB (${HARD_LIMIT_BYTES} bytes)"

  if (( DMG_BYTES > HARD_LIMIT_BYTES )); then
    echo "FAIL [Guardrail 1]: ${CAND_NAME} (${DMG_MB} MB / ${DMG_BYTES} bytes) EXCEEDS 50 MB HARD CI FAIL GATE!" >&2
    exit 1
  elif (( DMG_BYTES > TARGET_LIMIT_BYTES )); then
    echo "WARN [Guardrail 1]: ${CAND_NAME} (${DMG_MB} MB) exceeds 45.00 MB target budget, though within 50.00 MB hard gate."
  else
    echo "PASS [Guardrail 1]: ${CAND_NAME} (${DMG_MB} MB) is well under the 45.00 MB target budget."
  fi
done

# ------------------------------------------------------------------------------
# 2. Zero Bundled AI Model Weights (.safetensors, .gguf, .onnx, .mlx, .mlmodelc)
# ------------------------------------------------------------------------------
WEIGHT_MATCHES=""

if [[ -d "$APP_PATH" ]]; then
  APP_WEIGHTS="$(find "$APP_PATH" -type f \( \
    -iname "*.safetensors" -o \
    -iname "*.gguf" -o \
    -iname "*.onnx" -o \
    -iname "*.mlx" -o \
    -iname "*.mlmodelc" \
  \) 2>/dev/null || true)"
  if [[ -n "$APP_WEIGHTS" ]]; then
    WEIGHT_MATCHES+="$APP_WEIGHTS"$'\n'
  fi
fi

REPO_WEIGHTS="$(find "$REPO_ROOT/atelier-core/src" "$REPO_ROOT/AtelierApp" \
  -path "$REPO_ROOT/AtelierApp/build" -prune -o \
  -type f \( \
    -iname "*.safetensors" -o \
    -iname "*.gguf" -o \
    -iname "*.onnx" -o \
    -iname "*.mlx" -o \
    -iname "*.mlmodelc" \
  \) -print 2>/dev/null || true)"

if [[ -n "$REPO_WEIGHTS" ]]; then
  WEIGHT_MATCHES+="$REPO_WEIGHTS"
fi

if [[ -n "${WEIGHT_MATCHES// /}" ]]; then
  echo "FAIL [Guardrail 2]: Bundled AI model weights detected (Tier 1/2 models must be opt-in runtime downloads only):" >&2
  echo "$WEIGHT_MATCHES" >&2
  exit 1
fi
echo "PASS [Guardrail 2]: Zero .safetensors, .gguf, .onnx, .mlx, or .mlmodelc weight files in .app or repo."

# ------------------------------------------------------------------------------
# 3. Zero Telemetry / Analytics / Crash-Reporting SDKs
# ------------------------------------------------------------------------------
TELEMETRY_PKG_REGEX='(sentry|mixpanel|amplitude|posthog|firebase|google-analytics|datadog|bugsnag|appsflyer|telemetrydeck|crashlytics|newrelic|@segment/)'
MANIFEST_FILES=(
  "$REPO_ROOT/atelier-core/Cargo.toml"
  "$REPO_ROOT/AtelierApp/project.yml"
  "$REPO_ROOT/package.json"
  "$REPO_ROOT/legacy-v1/package.json"
)

for manifest in "${MANIFEST_FILES[@]}"; do
  if [[ -f "$manifest" ]]; then
    if grep -iE "$TELEMETRY_PKG_REGEX" "$manifest" >/dev/null 2>&1; then
      echo "FAIL [Guardrail 3]: Prohibited telemetry dependency detected in $manifest:" >&2
      grep -inE "$TELEMETRY_PKG_REGEX" "$manifest" >&2
      exit 1
    fi
  fi
done

TELEMETRY_IMPORT_REGEX='^[[:space:]]*(import|use)[[:space:]]+(Sentry|Mixpanel|Amplitude|PostHog|Firebase|TelemetryDeck|Bugsnag|Datadog)\b'
for src_dir in "$REPO_ROOT/AtelierApp/Sources" "$REPO_ROOT/atelier-core/src"; do
  if [[ -d "$src_dir" ]]; then
    if grep -rnE "$TELEMETRY_IMPORT_REGEX" "$src_dir" >/dev/null 2>&1; then
      echo "FAIL [Guardrail 3]: Prohibited telemetry SDK import detected in $src_dir:" >&2
      grep -rnE "$TELEMETRY_IMPORT_REGEX" "$src_dir" >&2
      exit 1
    fi
  fi
done
echo "PASS [Guardrail 3]: Zero telemetry, analytics, or remote crash-reporting SDKs detected."

# ------------------------------------------------------------------------------
# 4. Offline Bundled Editorial Fonts Budget (< 3.5 MB)
# ------------------------------------------------------------------------------
FONTS_DIR="$REPO_ROOT/AtelierApp/Resources/Fonts"
if [[ -d "$APP_PATH/Contents/Resources/Fonts" ]]; then
  FONTS_DIR="$APP_PATH/Contents/Resources/Fonts"
fi

FONT_TOTAL_BYTES=0
FONT_COUNT=0
for ttf in "$FONTS_DIR"/*.ttf; do
  if [[ -f "$ttf" ]]; then
    b="$(file_size_bytes "$ttf")"
    FONT_TOTAL_BYTES=$(( FONT_TOTAL_BYTES + b ))
    FONT_COUNT=$(( FONT_COUNT + 1 ))
  fi
done

FONT_MB="$(awk -v b="$FONT_TOTAL_BYTES" 'BEGIN { printf "%.2f", b / (1024.0 * 1024.0) }')"
if (( FONT_COUNT < 3 )); then
  echo "FAIL [Guardrail 4]: Expected at least 3 bundled variable .ttf fonts in $FONTS_DIR, found $FONT_COUNT" >&2
  exit 1
fi
if (( FONT_TOTAL_BYTES > FONTS_LIMIT_BYTES )); then
  echo "FAIL [Guardrail 4]: Fonts directory ($FONT_MB MB / $FONT_TOTAL_BYTES bytes) exceeds 3.50 MB limit!" >&2
  exit 1
fi
echo "PASS [Guardrail 4]: $FONT_COUNT offline variable .ttf fonts verified (${FONT_MB} MB / ${FONT_TOTAL_BYTES} bytes < 3.50 MB)."

echo "================================================================"
echo " ALL RELEASE GUARDRAILS PASSED"
echo "================================================================"
