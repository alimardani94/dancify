#!/bin/sh
# Builds Dancify.app into ./build. Usage: ./build.sh [Debug|Release]
cd "$(dirname "$0")" || exit 1
xcodebuild -project Dancify.xcodeproj -scheme Dancify -configuration "${1:-Release}" \
  -derivedDataPath build -destination 'platform=macOS' build 2>/dev/null \
  | grep -E "(error|warning): |\*\* BUILD" | sort -u
