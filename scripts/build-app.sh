#!/bin/sh
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${CONFIG:-release}"
MACOS_VERSION="${MACOS_VERSION:-14.0}"

APP="$ROOT/build/IronTomato.app"
STAGE="$ROOT/build/universal"

cd "$ROOT"

# Build both slices on any Mac: the macOS SDK supports cross-compiling the other
# architecture, so an Apple Silicon machine can produce the Intel slice too.
for arch in arm64 x86_64; do
    triple="$arch-apple-macosx$MACOS_VERSION"
    scratch="$ROOT/build/swiftpm/$arch"
    swift build -c "$CONFIG" --triple "$triple" --scratch-path "$scratch"
    bin_dir="$(swift build -c "$CONFIG" --triple "$triple" --scratch-path "$scratch" --show-bin-path | tail -n 1)"
    mkdir -p "$STAGE/$arch"
    cp "$bin_dir/IronTomato" "$STAGE/$arch/IronTomato"
    cp "$bin_dir/irontomato-helper" "$STAGE/$arch/irontomato-helper"
done

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Library/Helper"

/usr/bin/lipo -create "$STAGE/arm64/IronTomato" "$STAGE/x86_64/IronTomato" \
    -output "$APP/Contents/MacOS/IronTomato"
/usr/bin/lipo -create "$STAGE/arm64/irontomato-helper" "$STAGE/x86_64/irontomato-helper" \
    -output "$APP/Contents/Library/Helper/com.irontomato.helper"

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

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
ZIP="$ROOT/build/IronTomato-$VERSION-universal.zip"
rm -f "$ZIP"
/usr/bin/ditto -c -k --keepParent "$APP" "$ZIP"

echo "Built $APP (arm64 + x86_64)"
echo "Release archive: $ZIP"
