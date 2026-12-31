#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/Modules
/usr/bin/xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 \
    -module-cache-path "$PWD/build/Modules" \
    Sources/Model.swift Sources/Codex.swift Sources/Clients.swift \
    Sources/GeminiUsage.swift Sources/Antigravity.swift Sources/VisibleStatus.swift Tests/main.swift \
    -lsqlite3 -o build/check
build/check "$@"
/usr/bin/xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 \
    -module-cache-path "$PWD/build/Modules" Sources/Model.swift \
    Sources/WindowVisibility.swift Tests/Visibility.swift -o build/visibility
build/visibility "$@"
/usr/bin/xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 -Osize \
    -module-cache-path "$PWD/build/Modules" Sources/{Model,Tokens,ClaudeTokens}.swift \
    Tests/TokenTests.swift Tests/ClaudeTokenTests.swift -o build/tokens
build/tokens "$@"
