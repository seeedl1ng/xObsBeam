#!/bin/bash
# Shared inventory and macOS validation helpers. Source this file from build scripts.
NATIVE_CODEC_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
NATIVE_CODEC_INVENTORY="$NATIVE_CODEC_ROOT/lib/NativeCodecs.props"
source "$(dirname "${BASH_SOURCE[0]}")/macos-common.sh"

native_codec_paths() {
  local rid="$1" count i path
  case "$rid" in win-x64|linux-x64|osx-arm64|osx-x64) ;; *) echo "Unsupported native codec RID: $rid" >&2; return 1 ;; esac
  count=$(xmllint --xpath "count(/Project/ItemGroup/NativeCodec[@Rid='$rid'])" "$NATIVE_CODEC_INVENTORY") || return
  if [ "$count" -eq 0 ]; then
    echo "No native codecs defined for $rid" >&2
    return 1
  fi
  for ((i=1; i<=count; i++)); do
    path=$(xmllint --xpath "string((/Project/ItemGroup/NativeCodec[@Rid='$rid'])[$i]/@Include)" "$NATIVE_CODEC_INVENTORY") || return
    printf '%s\n' "$path"
  done
}

copy_native_codecs() {
  local rid="$1" destination="$2" source_dir="${3:-}" paths relative source
  paths=$(native_codec_paths "$rid") || return
  # Validate every input before copying any files.
  while IFS= read -r relative; do
    source="$NATIVE_CODEC_ROOT/lib/$relative"
    [ -z "$source_dir" ] || source="$source_dir/${relative##*/}"
    if [ ! -f "$source" ]; then
      echo "Missing native codec: $source. Run the native-library update task for $rid." >&2
      return 1
    fi
    case "$rid" in
      osx-arm64) validate_macos_binary "$source" arm64 || return ;;
      osx-x64) validate_macos_binary "$source" x86_64 || return ;;
    esac
  done <<< "$paths"
  mkdir -p "$destination" || return
  while IFS= read -r relative; do
    source="$NATIVE_CODEC_ROOT/lib/$relative"
    [ -z "$source_dir" ] || source="$source_dir/${relative##*/}"
    cp "$source" "$destination/" || return
  done <<< "$paths"
}
