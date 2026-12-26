#!/bin/bash
# Publish the plugin using reviewed prebuilts; never rebuild native codecs here.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SRC_DIR="$(dirname "$SCRIPT_DIR")"
source "$SCRIPT_DIR/native-codecs.sh"
case "${1:-}" in
  osx-arm64) arch=arm64 ;;
  osx-x64) arch=x86_64 ;;
  *) echo "Usage: $0 osx-arm64|osx-x64" >&2; exit 1 ;;
esac
rid="$1"
OUTPUT_DIR="$SRC_DIR/publish/$rid"
export MACOSX_DEPLOYMENT_TARGET="$MACOS_PLUGIN_MIN_VERSION"

# Validate all prebuilts before starting the expensive NativeAOT build. MSBuild
# copies the same inventory into both normal build and publish output.
paths=$(native_codec_paths "$rid")
while IFS= read -r relative; do
  validate_macos_binary "$NATIVE_CODEC_ROOT/lib/$relative" "$arch"
done <<< "$paths"

cd "$SRC_DIR"
dotnet publish -c Release -o "$OUTPUT_DIR" -r "$rid" \
  /p:AppleMinOSVersion="$MACOS_PLUGIN_MIN_VERSION" \
  /p:DefineConstants=MACOS /p:NativeLib=Shared /p:SelfContained=true
validate_macos_binary "$OUTPUT_DIR/xObsBeam.dylib" "$arch" "$MACOS_PLUGIN_MIN_VERSION"
echo "Published $rid to $OUTPUT_DIR using checked-in native codecs."
