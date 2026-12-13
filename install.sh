#!/bin/bash
# Build MemoryBar, install it as ~/Applications/MemoryBar.app, and (re)start it
# through a launch agent that opens it at login and restarts it after a crash,
# the same shape as usage-bar. The bundle is LSUIElement so the app lives in
# the menu bar with no Dock icon, and KeepAlive restarts only an unclean exit
# so the popup's Quit button sticks.
set -euo pipefail
cd "$(dirname "$0")"

label=com.bradley-mankoff.memory-bar
app="$HOME/Applications/MemoryBar.app"
agent="$HOME/Library/LaunchAgents/$label.plist"

swift build -c release

# A Mac that installed under the old name keeps one menu bar item: stop the old login
# job and delete its plist, so no old job starts the app beside the new one. This runs
# only once the build has succeeded, so a Mac that cannot build keeps the app it has.
# The check is launchd having the job loaded or the plist being there, because a job
# loaded without a plist still runs until the next login, and a plist whose job is not
# loaded yet would be loaded at the next login. The app itself keeps its name and
# folder, so there is no old app to delete.
old_label=com.bradley-mankoff.memorybar
old_agent="$HOME/Library/LaunchAgents/$old_label.plist"
if launchctl print "gui/$UID/$old_label" >/dev/null 2>&1 || [ -e "$old_agent" ]; then
    launchctl bootout "gui/$UID/$old_label" 2>/dev/null || true
    rm -f "$old_agent"
fi

mkdir -p "$app/Contents/MacOS"
cp -f .build/release/MemoryBar "$app/Contents/MacOS/MemoryBar"
cat > "$app/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>MemoryBar</string>
    <key>CFBundleIdentifier</key><string>$label</string>
    <key>CFBundleName</key><string>MemoryBar</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
EOF
codesign --force --sign - "$app"

cat > "$agent" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>$label</string>
    <key>ProgramArguments</key>
    <array><string>$app/Contents/MacOS/MemoryBar</string></array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
</dict>
</plist>
EOF
# Reload rather than kickstart: launchd pins a loaded job to the cdhash of the
# binary it first saw, so after a rebuild a kickstart dies with "Launch
# Constraint Violation" (macOS 27). A fresh bootstrap records the new hash.
launchctl bootout "gui/$UID/$label" 2>/dev/null || true
# bootout returns before the job is gone; bootstrapping too early fails with error 5.
for _ in $(seq 50); do launchctl print "gui/$UID/$label" >/dev/null 2>&1 || break; sleep 0.1; done
launchctl bootstrap "gui/$UID" "$agent"
