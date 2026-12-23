#!/bin/sh
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="/Applications/IronTomato.app"

"$ROOT/scripts/build-app.sh"

if [ ! -w /Applications ]; then
    echo "Нет прав на запись в /Applications. Запустите установку из учётной записи администратора." >&2
    exit 1
fi

pkill -x IronTomato >/dev/null 2>&1 || true
i=0
while pgrep -x IronTomato >/dev/null 2>&1 && [ "$i" -lt 40 ]; do
    /bin/sleep 0.1
    i=$((i + 1))
done
rm -rf "$DEST"
cp -R "$ROOT/build/IronTomato.app" "$DEST"
echo "Установлено в $DEST"
/bin/sleep 0.3
open "$DEST"
