#!/bin/bash
# Build Chordata, install it to ~/Applications, and start it now and at every login.
set -euo pipefail
cd "$(dirname "$0")"

LABEL=local.chordata
SERVICE="gui/$(id -u)/$LABEL"
# Safety: never let a launchctl command target the whole GUI session.
[[ "$LABEL" == "local.chordata" && "$SERVICE" == gui/*/local.chordata ]] || { echo "bad service label" >&2; exit 1; }

# Xcode's toolchain (a standalone swift.org toolchain may lack AppKit/XCTest bits).
if [ -d /Applications/Xcode.app ]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
  SWIFT="$DEVELOPER_DIR/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift"
else
  SWIFT=swift
fi
"$SWIFT" build -c release

APP="$HOME/Applications/Chordata.app"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/Chordata "$APP/Contents/MacOS/Chordata"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP" >/dev/null 2>&1

PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
mkdir -p "$(dirname "$PLIST")"
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$APP/Contents/MacOS/Chordata</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
PL

# Stop the old copy (if any) and wait for it to exit; bootout is asynchronous.
launchctl bootout "$SERVICE" 2>/dev/null || true
for _ in $(seq 1 50); do
  launchctl print "$SERVICE" >/dev/null 2>&1 || break
  sleep 0.1
done
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "Chordata installed and running. Look for the piano keys in your menu bar."
