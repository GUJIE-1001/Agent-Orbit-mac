#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
id="$(cat Browser/Native/extension-id.txt)"
/usr/bin/xcrun clang -Os -Wall -Wextra -Werror -target arm64-apple-macosx14.0 -DEXTENSION_ID="\"$id\"" Browser/Native/bridge.c -framework CoreFoundation -o build/GeminiLink
/usr/bin/codesign --force --sign - --timestamp=none build/GeminiLink
/usr/bin/codesign --verify --strict build/GeminiLink
/usr/bin/python3 -m json.tool Browser/GeminiBridge/manifest.json >/dev/null
/usr/bin/du -h build/GeminiLink Browser/GeminiBridge
stage="$(/usr/bin/mktemp -d "$PWD/build/.bridge.XXXXXXXX")"
trap '/bin/rm -rf -- "$stage"' EXIT
bundle="$stage/Agent Orbit Gemini.app"
files="$bundle/Contents/Resources"
mkdir -p "$files/GeminiBridge/icons" "$bundle/Contents/MacOS" build/Modules
cp -X Browser/GeminiBridge/{manifest.json,meter.js,worker.js,plans.js,turns.js} "$files/GeminiBridge/"
cp -X Browser/GeminiBridge/icons/{16,32,48,128}.png "$files/GeminiBridge/icons/"
cp -X Browser/Native/extension-id.txt build/GeminiLink "$files/"
version="$(/usr/bin/plutil -extract version raw Browser/GeminiBridge/manifest.json)"
cat > "$bundle/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Installer</string>
<key>CFBundleName</key><string>Agent Orbit Gemini</string>
<key>CFBundleIdentifier</key><string>local.clearlove.AgentIsland.GeminiInstaller</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
</dict></plist>
PLIST
mkdir "$stage/AppIcon.iconset"
for n in 16 32 128; do cp -X "Browser/GeminiBridge/icons/$n.png" "$stage/AppIcon.iconset/icon_$n"x"$n.png"; done
cp -X Browser/GeminiBridge/icons/32.png "$stage/AppIcon.iconset/icon_16x16@2x.png"
cp -X docs/images/icon.png "$stage/AppIcon.iconset/icon_128x128@2x.png"
/usr/bin/iconutil --convert icns -o "$files/AppIcon.icns" "$stage/AppIcon.iconset"
/usr/bin/xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 -Osize -module-cache-path "$PWD/build/Modules" \
    Browser/Installer.swift -o "$bundle/Contents/MacOS/Installer"
/usr/bin/codesign --force --sign - --timestamp=none "$bundle"
/usr/bin/codesign --verify --strict --deep "$bundle"
/usr/bin/ditto -ck --zlibCompressionLevel 9 --norsrc --noextattr --keepParent "$bundle" "$stage/Agent-Orbit-Gemini-macOS-arm64.zip"
mv "$stage/Agent-Orbit-Gemini-macOS-arm64.zip" build/
