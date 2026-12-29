#!/bin/bash
# Shared by the single-architecture build, universal build, packaging and local test.
# Match .NET 11 NativeAOT's macOS target.
MACOS_PLUGIN_MIN_VERSION=14.0

macos_project() {
  local projects=("$SRC_DIR"/*.csproj)
  if [ "${#projects[@]}" -ne 1 ] || [ ! -f "${projects[0]}" ]; then
    echo "Expected one plugin project in $SRC_DIR" >&2
    return 1
  fi
  PLUGIN_NAME=$(basename "${projects[0]}" .csproj)
  BUNDLE_ID="com.yorvex.$(printf '%s' "$PLUGIN_NAME" | tr '[:upper:]' '[:lower:]')"
  VERSION=$(xmllint --xpath 'string((/Project/PropertyGroup/VersionPrefix | /Project/PropertyGroup/AssemblyVersion)[1])' "${projects[0]}")
  if [[ ! "$VERSION" =~ ^[0-9]+(\.[0-9]+){1,3}$ ]]; then
    echo "Expected a numeric VersionPrefix or AssemblyVersion in ${projects[0]}" >&2
    return 1
  fi
}

validate_macos_binary() {
  local binary="$1" expected_archs="$2" max_minos="${3:-12.0}" actual_archs arch version
  if [ ! -s "$binary" ]; then
    echo "Missing or empty macOS binary: $binary" >&2
    return 1
  fi
  actual_archs=$(lipo -archs "$binary" | awk '{$1=$1; print}') || return
  # Universal slices may be listed in either order.
  if [ "$actual_archs" != "$expected_archs" ] &&
     ! { [ "$expected_archs" = "x86_64 arm64" ] && [ "$actual_archs" = "arm64 x86_64" ]; }; then
    echo "Unexpected architectures in $binary: $actual_archs (expected $expected_archs)" >&2
    return 1
  fi
  # Query each slice explicitly: some otool versions report only the host slice for -arch all.
  for arch in $expected_archs; do
    version=$(otool -arch "$arch" -l "$binary" | awk '
      $1 == "cmd" { command = $2 }
      command == "LC_BUILD_VERSION" && $1 == "minos" { print $2 }
      command == "LC_VERSION_MIN_MACOSX" && $1 == "version" { print $2 }') || return
    if [[ ! "$version" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]]; then
      echo "Missing or invalid macOS deployment metadata for $arch in $binary" >&2
      return 1
    fi
    if ! awk -v version="$version" -v limit="$max_minos" 'BEGIN {
      split(version, actual, ".")
      split(limit, expected, ".")
      for (i = 1; i <= 3; i++)
        if (actual[i] + 0 != expected[i] + 0)
          exit (actual[i] + 0 > expected[i] + 0)
    }'; then
      echo "$binary ($arch) requires macOS $version; expected macOS $max_minos or earlier" >&2
      return 1
    fi
  done
}

write_plugin_plist() {
  cat > "$1" << PLISTEOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>English</string>
    <key>CFBundleExecutable</key>
    <string>$PLUGIN_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$PLUGIN_NAME</string>
    <key>CFBundlePackageType</key>
    <string>BNDL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$VERSION</string>
    <key>NSHumanReadableCopyright</key>
    <string>© 2023-2026 YorVeX, https://github.com/YorVeX. Licensed under MIT.</string>
    <key>CFBundleGetInfoString</key>
    <string>$VERSION, Copyright © 2023-2026 YorVeX</string>
    <key>LSMinimumSystemVersion</key>
    <string>$MACOS_PLUGIN_MIN_VERSION</string>
</dict>
</plist>
PLISTEOF
  plutil -lint "$1"
}
