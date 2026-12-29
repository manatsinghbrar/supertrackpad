#!/bin/zsh
# Runs the gesture tests, then builds and signs build/SuperTrackpad.app.
set -euo pipefail
cd "${0:A:h}"
app=build/SuperTrackpad.app
mkdir -p $app/Contents/MacOS
swiftc -swift-version 5 Sources/Gesture.swift Tests/main.swift -o build/tests & tests=$!
swiftc -swift-version 5 -O -target arm64-apple-macosx14.0 Sources/*.swift -o $app/Contents/MacOS/SuperTrackpad & main=$!
wait $tests; wait $main
build/tests
cp Info.plist $app/Contents/Info.plist
# A stable identity keeps the Accessibility permission across rebuilds; "-" (ad hoc) does not.
identity=$(security find-identity -v -p codesigning | awk '/^ *1\)/ {print $2}')
codesign --force --timestamp=none --sign "${identity:--}" $app
echo "Built $PWD/$app"
