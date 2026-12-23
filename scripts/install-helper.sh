#!/bin/sh
set -eu

RESOURCES_DIR="$(cd "$(dirname "$0")" && pwd)"
HELPER_SRC="$RESOURCES_DIR/../Library/Helper/com.irontomato.helper"
LABEL="com.irontomato.helper"
HELPER_DST="/Library/PrivilegedHelperTools/$LABEL"
PLIST="/Library/LaunchDaemons/$LABEL.plist"
STATE_DIR="/Library/Application Support/IronTomato"

if [ ! -x "$HELPER_SRC" ]; then
    echo "Не найден бинарник помощника: $HELPER_SRC" >&2
    exit 1
fi

/bin/launchctl bootout "system/$LABEL" >/dev/null 2>&1 || true
i=0
while /bin/launchctl print "system/$LABEL" >/dev/null 2>&1 && [ "$i" -lt 30 ]; do
    /bin/sleep 0.1
    i=$((i + 1))
done

/usr/bin/install -d -o root -g wheel -m 755 /Library/PrivilegedHelperTools
/usr/bin/install -d -o root -g wheel -m 700 "$STATE_DIR"
/usr/bin/install -o root -g wheel -m 755 "$HELPER_SRC" "$HELPER_DST"

/bin/cat > "$PLIST" <<'PLIST_EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>com.irontomato.helper</string>
	<key>ProgramArguments</key>
	<array>
		<string>/Library/PrivilegedHelperTools/com.irontomato.helper</string>
	</array>
	<key>MachServices</key>
	<dict>
		<key>com.irontomato.helper</key>
		<true/>
	</dict>
	<key>RunAtLoad</key>
	<true/>
	<key>KeepAlive</key>
	<true/>
	<key>ThrottleInterval</key>
	<integer>5</integer>
</dict>
</plist>
PLIST_EOF
/usr/sbin/chown root:wheel "$PLIST"
/bin/chmod 644 "$PLIST"

/bin/launchctl enable "system/$LABEL" >/dev/null 2>&1 || true
/bin/launchctl bootstrap system "$PLIST"
/bin/launchctl kickstart "system/$LABEL" >/dev/null 2>&1 || true
echo "IronTomato helper installed."
