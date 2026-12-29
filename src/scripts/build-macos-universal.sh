#!/bin/bash
# Build a universal OBS plugin from the two validated architecture builds.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SRC_DIR="$(dirname "$SCRIPT_DIR")"
source "$SCRIPT_DIR/native-codecs.sh"
macos_project
OUTPUT_DIR="$SRC_DIR/publish"

echo "=== Building $PLUGIN_NAME v$VERSION for macOS Universal ==="

# 1. Build for arm64
echo ""
echo "[1/7] Building for arm64..."
( cd "$SCRIPT_DIR" && bash build-osx-arm64.sh )

# 2. Build for x64
echo ""
echo "[2/7] Building for x64..."
( cd "$SCRIPT_DIR" && bash build-osx-x64.sh )

# 3. Create universal binaries with lipo
echo ""
echo "[3/7] Creating universal binaries..."
UNIVERSAL_DIR="$OUTPUT_DIR/macos-universal"
rm -rf "$UNIVERSAL_DIR"
mkdir -p "$UNIVERSAL_DIR"

# Combine the .NET plugin dylib
lipo -create \
  "$OUTPUT_DIR/osx-arm64/$PLUGIN_NAME.dylib" \
  "$OUTPUT_DIR/osx-x64/$PLUGIN_NAME.dylib" \
  -output "$UNIVERSAL_DIR/$PLUGIN_NAME.dylib"
echo "Universal plugin binary created: $UNIVERSAL_DIR/$PLUGIN_NAME.dylib"
lipo -info "$UNIVERSAL_DIR/$PLUGIN_NAME.dylib"

# Combine the native codec files listed in the shared inventory.
native_paths=$(native_codec_paths osx-arm64)
while IFS= read -r relative; do
  filename="${relative##*/}"
  lipo -create "$OUTPUT_DIR/osx-arm64/$filename" "$OUTPUT_DIR/osx-x64/$filename" \
    -output "$UNIVERSAL_DIR/$filename"
  validate_macos_binary "$UNIVERSAL_DIR/$filename" "x86_64 arm64"
done <<< "$native_paths"
validate_macos_binary "$UNIVERSAL_DIR/$PLUGIN_NAME.dylib" "x86_64 arm64" "$MACOS_PLUGIN_MIN_VERSION"

# 4. Create staging directory (browsable plain files, not a .plugin bundle)
echo ""
echo "[4/7] Creating staging directory..."

RELEASE_DIR="$SRC_DIR/release/macos-universal"
STAGING_ROOT="$RELEASE_DIR/staging"
BUNDLE_BIN_DIR="$STAGING_ROOT/bin"
BUNDLE_DATA_DIR="$STAGING_ROOT/data"

rm -rf "$STAGING_ROOT"
mkdir -p "$BUNDLE_BIN_DIR"
mkdir -p "$BUNDLE_DATA_DIR/locale"

# OBS expects the bundle executable without the .dylib extension.
cp "$UNIVERSAL_DIR/$PLUGIN_NAME.dylib" "$BUNDLE_BIN_DIR/$PLUGIN_NAME"

# Copy the bundled universal native libraries
while IFS= read -r relative; do
  cp "$UNIVERSAL_DIR/${relative##*/}" "$BUNDLE_BIN_DIR/"
done <<< "$native_paths"

# A missing default locale must fail the build, not create an incomplete bundle.
test -s "$SRC_DIR/locale/en-US.ini"
cp "$SRC_DIR/locale/"*.ini "$BUNDLE_DATA_DIR/locale/"

# 5. Create Info.plist in staging (metadata for the plugin bundle)
echo ""
echo "[5/7] Creating Info.plist..."
write_plugin_plist "$STAGING_ROOT/Info.plist"

# 6. Verify staging structure
echo ""
echo "[6/7] Staging directory structure:"
find "$STAGING_ROOT" -type f | sort

# 7. Summary
echo ""
echo "[7/7] === Build complete! ==="
echo "Staging directory: $STAGING_ROOT"
echo "Universal binaries: $UNIVERSAL_DIR"
echo ""
echo "Note: libjpeg-turbo (turbojpeg) is NOT bundled. On the target machine install it via Homebrew:"
echo "  brew install libjpeg-turbo"
echo ""
echo "Next step: run release-macos-universal.sh to create the .plugin bundle and installers."
