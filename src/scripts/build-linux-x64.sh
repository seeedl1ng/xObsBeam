#!/bin/sh
cd "$(dirname "$0")/.." || exit 1
exec dotnet publish -c Release -o publish/linux-x64 -r linux-x64 /p:NativeLib=Shared /p:SelfContained=true
