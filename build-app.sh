#!/bin/zsh
# Builds MagicPad.app and installs it in ~/Applications.
# Ad-hoc signed (no Developer ID). After each rebuild macOS asks for Accessibility again:
# System Settings > Privacy & Security > Accessibility, remove MagicPad, then add it again.
set -euo pipefail
cd "${0:A:h}"

swift test
swift build -c release

APP=build/MagicPad.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/MagicPad "$APP/Contents/MacOS/MagicPad"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>io.github.vcspr.magicpad</string>
    <key>CFBundleName</key><string>MagicPad</string>
    <key>CFBundleExecutable</key><string>MagicPad</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - --identifier io.github.vcspr.magicpad "$APP"

mkdir -p ~/Applications
pkill -x MagicPad 2>/dev/null || true
rm -rf ~/Applications/MagicPad.app
cp -R "$APP" ~/Applications/
echo "Installed: ~/Applications/MagicPad.app"
