#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="build/Unsigned/Contents"
cache="/private/tmp/AgentIsland-modules"
mkdir -p "$app/MacOS" "$app/Resources" build/AppIcon.iconset build/verification
cp Info.plist "$app/Info.plist"
/usr/bin/plutil -lint "$app/Info.plist"
if [[ ! -f "$app/Resources/AppIcon.icns" || Icon.swift -nt "$app/Resources/AppIcon.icns" ]]; then
    /usr/bin/xcrun swift -module-cache-path "$cache" Icon.swift build/AppIcon.iconset
    /usr/bin/iconutil --convert icns -o "$app/Resources/AppIcon.icns" build/AppIcon.iconset
fi
cp Assets/Lobe-LICENSE.txt "$app/Resources/"
for f in Assets/*.png; do
    /usr/bin/sips -Z 96 "$f" --out "$app/Resources/$(basename "$f")" >/dev/null
done
/usr/bin/xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 \
    -Osize -whole-module-optimization -module-cache-path "$cache" \
    Sources/*.swift -lsqlite3 -o "$app/MacOS/AgentIsland"
# Stage away from iCloud's File Provider metadata before signing.
stage="$(/usr/bin/mktemp -d /private/tmp/AgentIsland-build.XXXXXXXX)"
bundle="$stage/Agent Island.app"
/usr/bin/ditto --noextattr --norsrc "build/Unsigned" "$bundle"
/usr/bin/codesign --force --sign - --timestamp=none "$bundle"
/usr/bin/codesign --verify --strict "$bundle"
/usr/bin/ditto -ck --keepParent "$bundle" "build/Agent-Island.zip"
printf '%s\n' "$bundle" > build/last-signed-app.txt
du -sh "$bundle"
