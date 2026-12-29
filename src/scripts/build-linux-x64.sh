#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
set -- ./*.csproj
if [ "$#" -ne 1 ] || [ ! -f "$1" ]; then
  echo "Expected one plugin project in $PWD" >&2
  exit 1
fi
project=$(basename "$1" .csproj)
output=publish/linux-x64
# Remove both naming variants so a stale module cannot mask a failed publish.
rm -f "$output/$project.so" "$output/$project.so.dbg" "$output/lib$project.so" "$output/lib$project.so.dbg"
dotnet publish -c Release -o "$output" -r linux-x64 /p:NativeLib=Shared /p:SelfContained=true
test -s "$output/$project.so" || { echo "Missing $output/$project.so" >&2; exit 1; }
