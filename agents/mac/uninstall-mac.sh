#!/bin/bash
# sudo bash uninstall-mac.sh
launchctl bootout system/nz.youare.gameclock 2>/dev/null || true
rm -f /Library/LaunchDaemons/nz.youare.gameclock.plist /var/db/gameclock-locked-since
rm -rf /usr/local/gameclock
echo "Game Clock agent removed."
