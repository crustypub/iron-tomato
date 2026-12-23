#!/bin/sh
set -eu

LABEL="com.irontomato.helper"
HELPER_DST="/Library/PrivilegedHelperTools/$LABEL"
PLIST="/Library/LaunchDaemons/$LABEL.plist"
STATE_DIR="/Library/Application Support/IronTomato"

/bin/launchctl bootout "system/$LABEL" >/dev/null 2>&1 || true
i=0
while /bin/launchctl print "system/$LABEL" >/dev/null 2>&1 && [ "$i" -lt 30 ]; do
    /bin/sleep 0.1
    i=$((i + 1))
done

if [ -x "$HELPER_DST" ]; then
    "$HELPER_DST" --cleanup
else
    echo "Внимание: бинарник помощника не найден, проверьте /etc/hosts вручную." >&2
fi

/bin/rm -f "$PLIST" "$HELPER_DST"
/bin/rm -rf "$STATE_DIR"
echo "IronTomato helper removed."
