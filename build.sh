#!/bin/sh
# Builds Dancer.app into ./build. Usage: ./build.sh [Debug|Release]
cd "$(dirname "$0")" || exit 1
xcodebuild -project Dancer.xcodeproj -scheme Dancer -configuration "${1:-Release}" \
  -derivedDataPath build -destination 'platform=macOS' build 2>/dev/null \
  | grep -E "(error|warning): |\*\* BUILD" | sort -u
