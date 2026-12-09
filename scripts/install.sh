#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE="$ROOT/build/MouseExtension.app"
DESTINATION="/Applications/MouseExtension.app"
LEGACY="$HOME/Applications/MouseExtension.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [ ! -d "$SOURCE" ]; then "$ROOT/scripts/build.sh"; fi
codesign --verify --deep --strict "$SOURCE"
for INSTALLED in "$DESTINATION" "$LEGACY"; do
    if pgrep -f "^$INSTALLED/Contents/MacOS/MouseExtension$" >/dev/null; then
        printf '请先从菜单栏退出 MouseExtension，再重新运行安装。\n' >&2
        exit 1
    fi
done
if [ -e "$DESTINATION" ]; then
    EXISTING_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$DESTINATION/Contents/Info.plist" 2>/dev/null || true)"
    if [ "$EXISTING_ID" != "local.mouseextension" ]; then
        printf 'Refusing to overwrite an unrelated app: %s\n' "$DESTINATION" >&2
        exit 1
    fi
    # Unload only our extension before replacing its signed executable.
    pluginkit -e ignore -i local.mouseextension.finder
fi
ditto "$SOURCE" "$DESTINATION"
codesign --verify --deep --strict "$DESTINATION"
# Retire the previous user-folder install only after the new copy verifies.
if [ -d "$LEGACY" ]; then
    LEGACY_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$LEGACY/Contents/Info.plist" 2>/dev/null || true)"
    if [ "$LEGACY_ID" = "local.mouseextension" ]; then
        pluginkit -r "$LEGACY/Contents/PlugIns/MouseExtensionFinder.appex"
        "$LSREGISTER" -u "$LEGACY"
        BACKUP_DIR="$(mktemp -d "$ROOT/build/previous-install.XXXXXX")"
        mv "$LEGACY" "$BACKUP_DIR/MouseExtension.app.disabled"
        printf '旧版已备份：%s\n' "$BACKUP_DIR/MouseExtension.app.disabled"
    fi
fi
"$LSREGISTER" -f "$DESTINATION"
pluginkit -a "$DESTINATION/Contents/PlugIns/MouseExtensionFinder.appex"
pluginkit -e use -i local.mouseextension.finder
open "$DESTINATION"
printf '已安装：%s\n若菜单未出现，请在 App 中打开 Finder 扩展设置并开启 MouseExtension Finder。\n' "$DESTINATION"
