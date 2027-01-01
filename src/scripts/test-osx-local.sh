#!/bin/bash
# Deploy the local architecture as an OBS plugin bundle, just like the release.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SRC_DIR="$(dirname "$SCRIPT_DIR")"
source "$SCRIPT_DIR/native-codecs.sh"
macos_project

arch=$(uname -m)
case "$arch" in
  arm64) rid=osx-arm64 ;;
  x86_64) rid=osx-x64 ;;
  *) echo "Unsupported architecture: $arch" >&2; exit 1 ;;
esac
build_dir="$SRC_DIR/publish/$rid"
validate_macos_binary "$build_dir/$PLUGIN_NAME.dylib" "$arch" "$MACOS_PLUGIN_MIN_VERSION"

# Prepare everything before replacing the previous test installation.
plugins="$HOME/Library/Application Support/obs-studio/plugins"
mkdir -p "$plugins"
stage=$(mktemp -d "$plugins/.$PLUGIN_NAME.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/Contents/MacOS" "$stage/Contents/Resources/locale"
cp "$build_dir/$PLUGIN_NAME.dylib" "$stage/Contents/MacOS/$PLUGIN_NAME"
copy_native_codecs "$rid" "$stage/Contents/MacOS" "$build_dir"
test -s "$SRC_DIR/locale/en-US.ini"
cp "$SRC_DIR/locale/"*.ini "$stage/Contents/Resources/locale/"
write_plugin_plist "$stage/Contents/Info.plist"

rm -rf "$plugins/$PLUGIN_NAME.plugin"
mv "$stage" "$plugins/$PLUGIN_NAME.plugin"
echo "Installed $plugins/$PLUGIN_NAME.plugin. Restart OBS Studio to load it."
echo "For JPEG compression, install libjpeg-turbo via Homebrew."
