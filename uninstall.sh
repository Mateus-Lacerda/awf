#!/bin/bash
set -e

LABEL="com.awf.always-type-fast"
PLIST_PATH="$HOME/Library/LaunchAgents/$LABEL.plist"

launchctl bootout gui/$(id -u) "$PLIST_PATH" >/dev/null 2>&1 || true
rm -f "$PLIST_PATH"
rm -rf "/Applications/awf.app"
rm -rf "$HOME/Library/Logs/awf"

echo "awf removed."
