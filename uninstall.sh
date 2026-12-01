#!/bin/bash
# Stop Chordata and remove the app and login agent. Leaves ~/.config/chordata (your config + log).
launchctl bootout "gui/$(id -u)/local.chordata" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/local.chordata.plist"
rm -rf "$HOME/Applications/Chordata.app"
echo "Chordata removed. Your config and practice log are still in ~/.config/chordata."
