#!/bin/bash
# One version for the Mac app and the Linux server: Resources/Info.plist must say what
# Sources/AudiobookCore/Model/AppVersion.swift says, the version and the build.
set -euo pipefail
cd "$(dirname "$0")/.."
source=Sources/AudiobookCore/Model/AppVersion.swift
code=$(grep -o 'current = "[^"]*"' "$source" | cut -d'"' -f2)
build=$(grep -o 'build = [0-9]*' "$source" | cut -d' ' -f3)
plist=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
plistBuild=$(plutil -extract CFBundleVersion raw Resources/Info.plist)
if [ "$code" != "$plist" ] || [ "$build" != "$plistBuild" ]; then
    echo "Version: AppVersion.swift says $code ($build), Info.plist says $plist ($plistBuild)"
    exit 1
fi
echo "Version $code ($build)"
