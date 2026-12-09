#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
APP="$ROOT/build/MouseExtension.app"
EXT="$APP/Contents/PlugIns/MouseExtensionFinder.appex"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$EXT/Contents/MacOS" "$ROOT/build/module-cache"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
ARCH="${ARCH:-$(uname -m)}"
FLAGS=(-sdk "$SDK" -target "$ARCH-apple-macosx13.0" -swift-version 5 -O -module-cache-path "$ROOT/build/module-cache")
xcrun swiftc "${FLAGS[@]}" Sources/Shared/Actions.swift Sources/App/*.swift -o "$APP/Contents/MacOS/MouseExtension" -framework AppKit -framework SwiftUI -framework FinderSync -framework ServiceManagement
xcrun swiftc "${FLAGS[@]}" -parse-as-library -application-extension -module-name MouseExtensionFinder Sources/Shared/Actions.swift Sources/FinderExtension/FinderSync.swift -o "$EXT/Contents/MacOS/MouseExtensionFinder" -framework AppKit -framework FinderSync -Xlinker -e -Xlinker _NSExtensionMain
cp Config/App-Info.plist "$APP/Contents/Info.plist"
cp Config/Extension-Info.plist "$EXT/Contents/Info.plist"
/usr/bin/python3 scripts/add-services.py "$APP/Contents/Info.plist"
xcrun swift -module-cache-path "$ROOT/build/module-cache" scripts/make-icon.swift "$ROOT/build"
iconutil -c icns "$ROOT/build/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
IDENTITY="${SIGN_IDENTITY:--}"
codesign --force --sign "$IDENTITY" --entitlements Config/Extension.entitlements "$EXT"
codesign --force --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict "$APP"
printf 'Built: %s\n' "$APP"
