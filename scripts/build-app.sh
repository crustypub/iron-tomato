#!/bin/sh
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${CONFIG:-release}"

cd "$ROOT"
swift build -c "$CONFIG"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

APP="$ROOT/build/IronTomato.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Library/Helper"

cp "$BIN_DIR/IronTomato" "$APP/Contents/MacOS/IronTomato"
cp "$BIN_DIR/irontomato-helper" "$APP/Contents/Library/Helper/com.irontomato.helper"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/scripts/install-helper.sh" "$APP/Contents/Resources/install-helper.sh"
cp "$ROOT/scripts/uninstall-helper.sh" "$APP/Contents/Resources/uninstall-helper.sh"
chmod 755 \
    "$APP/Contents/MacOS/IronTomato" \
    "$APP/Contents/Library/Helper/com.irontomato.helper" \
    "$APP/Contents/Resources/install-helper.sh" \
    "$APP/Contents/Resources/uninstall-helper.sh"

if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
    /usr/libexec/PlistBuddy -c "Delete :CFBundleIconFile" "$APP/Contents/Info.plist" >/dev/null 2>&1 || true
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist"
fi

/usr/bin/codesign --force --sign - --timestamp=none "$APP/Contents/Library/Helper/com.irontomato.helper"
/usr/bin/codesign --force --sign - --timestamp=none "$APP"
/usr/bin/codesign --verify --deep --strict "$APP"

echo "Built $APP"
