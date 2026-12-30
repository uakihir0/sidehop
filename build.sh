#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
xcodegen generate
xcodebuild -project SideHop.xcodeproj -scheme SideHop -configuration Release \
    -destination "platform=macOS,arch=arm64" -derivedDataPath .build/DerivedData \
    ARCHS=arm64 CODE_SIGN_IDENTITY="${SIGNING_IDENTITY:--}" build
app="$PWD/.build/DerivedData/Build/Products/Release/SideHop.app"
codesign --verify --deep --strict "$app"
/usr/libexec/PlistBuddy -c "Print :NSBluetoothAlwaysUsageDescription" "$app/Contents/Info.plist"
test "$(/usr/libexec/PlistBuddy -c 'Print :LSUIElement' "$app/Contents/Info.plist")" = true
echo "$app"
