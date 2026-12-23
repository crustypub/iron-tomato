#!/bin/sh
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE="$ROOT/Resources/IconSource/icon.jpeg"
WORK="$ROOT/build/icon"
ICONSET="$WORK/AppIcon.iconset"
MASTER="$WORK/AppIcon-1024.png"

if [ ! -f "$SOURCE" ]; then
    echo "Не найден исходник иконки: $SOURCE" >&2
    exit 1
fi

rm -rf "$WORK"
mkdir -p "$ICONSET"
swift "$ROOT/scripts/make-icon.swift" "$SOURCE" "$MASTER"

for spec in \
    "16 icon_16x16.png" \
    "32 icon_16x16@2x.png" \
    "32 icon_32x32.png" \
    "64 icon_32x32@2x.png" \
    "128 icon_128x128.png" \
    "256 icon_128x128@2x.png" \
    "256 icon_256x256.png" \
    "512 icon_256x256@2x.png" \
    "512 icon_512x512.png" \
    "1024 icon_512x512@2x.png"
do
    size="${spec%% *}"
    name="${spec#* }"
    /usr/bin/sips -z "$size" "$size" "$MASTER" --out "$ICONSET/$name" >/dev/null
done

/usr/bin/iconutil -c icns "$ICONSET" -o "$ROOT/Resources/AppIcon.icns"
/usr/bin/sips -z 512 512 "$MASTER" --out "$ROOT/Resources/IconSource/icon.png" >/dev/null
echo "Generated $ROOT/Resources/AppIcon.icns and $ROOT/Resources/IconSource/icon.png from $SOURCE"
