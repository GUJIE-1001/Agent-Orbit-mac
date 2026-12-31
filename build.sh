#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
# All generated files stay in the ignored build directory.
mkdir -p build/Modules
stage="$(/usr/bin/mktemp -d "$PWD/build/.release.XXXXXXXX")"
trap '/bin/rm -rf -- "$stage"' EXIT
bundle="$stage/Agent Orbit.app"
app="$bundle/Contents"
cache="$PWD/build/Modules"
mkdir -p "$app/MacOS" "$app/Resources"
/bin/cp -X Info.plist "$app/Info.plist"
/usr/bin/plutil -lint "$app/Info.plist"
if [[ ! -f build/Orbit.icns || Icon.swift -nt build/Orbit.icns ]]; then
    mkdir -p "$stage/AppIcon.iconset"
    /usr/bin/xcrun swiftc -O -module-cache-path "$cache" Icon.swift -o "$stage/render"
    "$stage/render" "$stage/AppIcon.iconset"
    /usr/bin/iconutil --convert icns -o build/Orbit.icns "$stage/AppIcon.iconset"
fi
/bin/cp -X build/Orbit.icns "$app/Resources/AppIcon.icns"
/bin/cp -X Assets/Lobe-LICENSE.txt "$app/Resources/Lobe-LICENSE.txt"
/bin/cp -X Sources/Archive.cjs "$app/Resources/Archive.cjs"
if [[ ! -f build/Orbit.png || OrbitArt.swift -nt build/Orbit.png ]]; then
    /usr/bin/xcrun swift -module-cache-path "$PWD/build/Modules" OrbitArt.swift build/Orbit.png
fi
/bin/cp -X build/Orbit.png "$app/Resources/"
for f in Assets/{openai-white,claude,gemini}.png; do
    /usr/bin/sips -Z 96 "$f" --out "$app/Resources/$(basename "$f")" >/dev/null
done
/usr/bin/xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 \
    -Osize -whole-module-optimization -Xlinker -dead_strip -module-cache-path "$cache" \
    Sources/*.swift -lsqlite3 -o "$app/MacOS/AgentOrbit"
/usr/bin/strip -x "$app/MacOS/AgentOrbit"
/usr/bin/codesign --force --sign - --timestamp=none "$bundle"
/usr/bin/codesign --verify --strict "$bundle"
/usr/bin/ditto -ck --norsrc --noextattr --keepParent "$bundle" "$stage/Agent-Orbit.zip"
/bin/mv "$stage/Agent-Orbit.zip" build/Agent-Orbit.zip
du -sh "$bundle" build/Agent-Orbit.zip
