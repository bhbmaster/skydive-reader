#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p Tests/Samples .build
if [[ "${1:-}" != "--skip-synthesis" ]]; then
  "${READER_BUNDLE:-Skydive Reader.app}/Contents/MacOS/SkydiveReader" --silent-check "$PWD/Tests/Samples"
fi
python3 Tests/check_audio.py
swiftc -parse-as-library -swift-version 5 -target arm64-apple-macosx14.0 -D TESTING Sources/*.swift Tests/Checks.swift -o .build/checks
.build/checks
swiftc -parse-as-library -swift-version 5 -target arm64-apple-macosx14.0 Sources/QuickEntry.swift Sources/Shortcuts.swift Tests/QuickReadWindow.swift -o .build/window-checks
.build/window-checks
