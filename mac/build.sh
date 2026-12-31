#!/bin/bash
# Builds "Effie.app" here. `./build.sh install` also puts it in ~/Applications.
set -euo pipefail
cd "$(dirname "$0")"
[ "$(uname -m)" = arm64 ] || { echo "Effie needs a Mac with Apple silicon."; exit 1; }
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 26 ] || { echo "Effie needs macOS 26 or later."; exit 1; }
xcrun --find swiftc >/dev/null 2>&1 || { echo "Install Apple's command line tools first: xcode-select --install"; exit 1; }
# Put together outside this folder: iCloud (which may sync the Desktop) adds marks to files that make signing fail.
OUT="build/Effie.app"; TMP=$(mktemp -d); trap 'rm -rf "${TMP:?}"' EXIT; APP="$TMP/Effie.app"
mkdir -p "$APP/Contents/MacOS"
swiftc -O -swift-version 5 -target arm64-apple-macosx26.0 Sources/*.swift -o "$APP/Contents/MacOS/Effie"
# The identifier keeps the app's first name, so existing permissions and settings carry over.
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.heyclaude.app</string>
<key>CFBundleName</key><string>Effie</string>
<key>CFBundleExecutable</key><string>Effie</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>${VERSION:-1.0.0}</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>NSMicrophoneUsageDescription</key><string>Effie listens for its wake phrase and your requests. Speech is transcribed on this Mac.</string>
<key>NSCameraUsageDescription</key><string>Effie takes a photo when you ask it to. The camera is on only for that moment.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Effie turns your speech into text on this Mac.</string>
<key>NSAppleEventsUsageDescription</key><string>Effie controls other apps when you ask it to.</string>
</dict></plist>
P
# A stable signature lets macOS remember the microphone permission across rebuilds.
# SIGN=- leaves out your own identity, for a copy you give to others.
ID=${SIGN:-$(security find-identity -v -p codesigning | awk '/[0-9A-F]{40}/{print $2; exit}')}
codesign --force --sign "${ID:--}" "$APP"
mkdir -p build && ditto "$APP" "$OUT"
if [ "${1:-}" = install ]; then
  mkdir -p ~/Applications && ditto "$APP" ~/Applications/"Effie.app" && echo "Installed in ~/Applications"
  zsh -ilc 'command -v claude' >/dev/null 2>&1 || echo "Note: Claude Code wasn't found. Install it and sign in: https://code.claude.com/docs"
fi
