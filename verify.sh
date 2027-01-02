#!/bin/bash
# Run in a macOS graphical session. The default suite writes panel captures
# to build/verification/. Use --profile to measure a separate optimized build.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/Modules build/verification
stage="$(/usr/bin/mktemp -d "$PWD/build/.verify.XXXXXXXX")"
trap '/bin/rm -rf -- "$stage"' EXIT
bundle="$stage/Island Tests.app"
app="$bundle/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
/bin/cp -X Info.plist "$app/Info.plist"
/usr/bin/plutil -replace CFBundleIdentifier -string local.island.PanelTests "$app/Info.plist"
/bin/cp -X Sources/Archive.cjs "$app/Resources/"
/bin/cp -X Assets/Recap/Credits.txt "$app/Resources/Illustration-Credits.txt"
/bin/cp -X Assets/Recap/recap-*.jpg Assets/Avatars/avatar-*.{jpg,png} "$app/Resources/"
if [[ ! -f build/Orbit.png || OrbitArt.swift -nt build/Orbit.png ]]; then
    /usr/bin/xcrun swift -module-cache-path "$PWD/build/Modules" OrbitArt.swift build/Orbit.png
fi
/bin/cp -X build/Orbit.png "$app/Resources/"
for f in Assets/{openai-white,claude,gemini,antigravity,grok,deepseek,kimi,minimax,qwen,doubao,glm,tencent,baidu,hermes,openclaw,opencode,cursor,copilot,workbuddy}.png; do
    /usr/bin/sips -Z 96 "$f" --out "$app/Resources/$(basename "$f")" >/dev/null
done
suite=PanelTests
if [[ "${1:-}" == --profile ]]; then suite=Performance; fi
optimization=-Osize
if [[ "${ORBIT_DEV_VERIFY:-0}" == 1 ]]; then optimization=-Onone; fi
# Compile the fixture next to the controller so its private hooks never ship.
cat Sources/Controller.swift "Tests/$suite.swift" > "$stage/Controller.swift"
files=()
for f in Sources/*.swift; do
    if [[ "$f" != Sources/Controller.swift ]]; then files+=("$f"); fi
done
if [[ "$suite" == PanelTests ]]; then
    files+=(Tests/{Routing,Session,Guard,PlanFee,RecapGit,OrbitProfile}Tests.swift)
    cat Tests/WorkspaceTests.swift Tests/PulseTests.swift >> "$stage/Controller.swift"
fi
/usr/bin/xcrun clang -target arm64-apple-macosx14.0 -Os -c Sources/ZstdReader.c -o "$stage/ZstdReader.o"
/usr/bin/xcrun swiftc -import-objc-header Sources/ZstdReader.h "$stage/ZstdReader.o" -swift-version 5 -target arm64-apple-macosx14.0 -D VERIFY \
    "$optimization" -whole-module-optimization -module-cache-path "$PWD/build/Modules" \
    "${files[@]}" "$stage/Controller.swift" -lsqlite3 -o "$app/MacOS/AgentOrbit"
/usr/bin/codesign --force --sign - --timestamp=none "$bundle"
"$app/MacOS/AgentOrbit" "$PWD/build/verification" "$@"
