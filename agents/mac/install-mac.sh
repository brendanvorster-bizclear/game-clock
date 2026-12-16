#!/bin/bash
# Run on the boy's Mac from an admin account:
#   sudo bash install-mac.sh bear brendan
# First word: eagle, bear or lion. Second (optional): Mac account short names never logged out, comma separated.
set -e
KID="$1"; SKIP="$2"
case "$KID" in eagle|bear|lion) ;; *) echo "Usage: sudo bash install-mac.sh <eagle|bear|lion> [skipuser,skipuser]"; exit 1;; esac
[ "$(id -u)" = 0 ] || { echo "Run with sudo."; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
mkdir -p /usr/local/gameclock
cp "$HERE/gameclock-agent.js" /usr/local/gameclock/
chown -R root:wheel /usr/local/gameclock && chmod 755 /usr/local/gameclock && chmod 644 /usr/local/gameclock/gameclock-agent.js
cat > /Library/LaunchDaemons/nz.youare.gameclock.plist <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>nz.youare.gameclock</string>
  <key>ProgramArguments</key><array>
    <string>/usr/bin/osascript</string><string>-l</string><string>JavaScript</string>
    <string>/usr/local/gameclock/gameclock-agent.js</string><string>$KID</string><string>$SKIP</string>
  </array>
  <key>StartInterval</key><integer>30</integer>
  <key>RunAtLoad</key><true/>
  <key>StandardOutPath</key><string>/usr/local/gameclock/agent.log</string>
  <key>StandardErrorPath</key><string>/usr/local/gameclock/agent.log</string>
</dict></plist>
EOF
chown root:wheel /Library/LaunchDaemons/nz.youare.gameclock.plist
chmod 644 /Library/LaunchDaemons/nz.youare.gameclock.plist
launchctl bootout system/nz.youare.gameclock 2>/dev/null || true
launchctl bootstrap system /Library/LaunchDaemons/nz.youare.gameclock.plist
echo "Game Clock agent installed for $KID. The boy's Mac account must be a Standard account."
