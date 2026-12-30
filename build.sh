#!/bin/zsh
# Runs the tests, then builds and signs build/SuperTrackpad.app.
set -euo pipefail
cd "${0:A:h}"
app=build/SuperTrackpad.app
mkdir -p $app/Contents/MacOS $app/Contents/Resources
swiftc -swift-version 5 Sources/Gesture.swift Sources/SnapRecord.swift Sources/ShortcutList.swift Tests/main.swift -o build/tests & tests=$!
swiftc -swift-version 5 -O -target arm64-apple-macosx14.0 Sources/*.swift -o $app/Contents/MacOS/SuperTrackpad & main=$!
wait $tests; wait $main
build/tests
cp Info.plist $app/Contents/Info.plist
cp Icon/AppIcon.icns $app/Contents/Resources/AppIcon.icns
# A certificate keeps the Accessibility permission across rebuilds; ad hoc ("-") does not.
# It must be chosen explicitly, because the signature can contain your name and email address.
codesign --force --timestamp=none --sign "${SIGN_IDENTITY:--}" $app
echo "Built $PWD/$app"
