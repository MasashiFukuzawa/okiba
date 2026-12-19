#!/bin/bash
# Builds Okiba and installs it in ~/Applications. Run it again to update.
set -euo pipefail
cd "$(dirname "$0")"

if ! xcode-select -p >/dev/null 2>&1; then
    echo "Install the Command Line Tools first: xcode-select --install" >&2
    exit 1
fi

swift build -c release --product Okiba
built="$(swift build -c release --show-bin-path)/Okiba"

# The installed app is replaced only after the build succeeds.
new=".build/Okiba.app"
rm -rf "$new"
mkdir -p "$new/Contents/MacOS" "$new/Contents/Resources"
cp "$built" "$new/Contents/MacOS/"
cp App/Info.plist "$new/Contents/"
cp App/AppIcon.icns "$new/Contents/Resources/"
codesign --force --sign - --entitlements App/Okiba.entitlements "$new"

app="$HOME/Applications/Okiba.app"
id="io.github.masashifukuzawa.okiba"
agent="$HOME/Library/LaunchAgents/$id.plist"

# Stop the running app. Files on the shelf are kept.
launchctl bootout "gui/$UID/$id" 2>/dev/null || true
while launchctl print "gui/$UID/$id" >/dev/null 2>&1; do sleep 0.1; done
pkill -f "^$app/Contents/MacOS/Okiba" || true   # in case it was opened directly

mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents"
rm -rf "$app"
mv "$new" "$app"

# Start at login and restart after a crash, but not after quitting from the menu.
cat > "$agent" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>$id</string>
    <key>ProgramArguments</key><array><string>$app/Contents/MacOS/Okiba</string></array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
    <key>LimitLoadToSessionType</key><string>Aqua</string>
    <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
PLIST
launchctl bootstrap "gui/$UID" "$agent"

echo "Okiba is installed and running. Look for the tray icon in the menu bar."
