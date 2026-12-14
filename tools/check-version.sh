#!/bin/bash
# One version for the Mac app and the Linux server: Resources/Info.plist must say what
# Sources/AudiobookCore/Model/AppVersion.swift says.
set -euo pipefail
cd "$(dirname "$0")/.."
code=$(grep -o 'current = "[^"]*"' Sources/AudiobookCore/Model/AppVersion.swift | cut -d'"' -f2)
plist=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
if [ "$code" != "$plist" ]; then
    echo "Version: AppVersion.swift says $code, Info.plist says $plist"
    exit 1
fi
echo "Version $code"
