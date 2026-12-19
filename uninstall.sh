#!/bin/bash
# Stops and removes Okiba.
set -euo pipefail
id="io.github.masashifukuzawa.okiba"

launchctl bootout "gui/$UID/$id" 2>/dev/null || true
pkill -f "^$HOME/Applications/Okiba.app/Contents/MacOS/Okiba" || true
rm -f "$HOME/Library/LaunchAgents/$id.plist"
rm -rf "$HOME/Applications/Okiba.app"

echo "Okiba is removed."
echo "To delete its files and settings too, move this folder to the Trash in Finder:"
echo "  ~/Library/Containers/$id"
