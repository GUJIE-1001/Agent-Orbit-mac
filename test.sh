#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
/usr/bin/xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 \
    -module-cache-path /private/tmp/AgentIsland-modules \
    Sources/Model.swift Sources/Codex.swift Sources/Clients.swift \
    Sources/GeminiUsage.swift Sources/VisibleStatus.swift Tests/main.swift \
    -lsqlite3 -o build/check
build/check "$@"
/usr/bin/xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 \
    -module-cache-path /private/tmp/AgentIsland-modules Sources/Model.swift \
    Sources/WindowVisibility.swift Tests/Visibility.swift -o build/visibility
build/visibility "$@"
