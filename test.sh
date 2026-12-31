#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/Modules
clients=(Sources/{Model,Codex,Clients,GeminiUsage,Antigravity,VisibleStatus,Permission}.swift)
compile_client_test() {
    /usr/bin/xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 \
        -module-cache-path "$PWD/build/Modules" "${clients[@]}" "$1" -lsqlite3 -o "$2"
}
compile_client_test Tests/main.swift build/check
build/check "$@"
if [[ " $* " == *" --ax "* ]]; then
    compile_client_test Tests/PermissionFixture.swift build/fixture
    build/fixture
fi
/usr/bin/xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 \
    -module-cache-path "$PWD/build/Modules" Sources/Model.swift \
    Sources/WindowVisibility.swift Tests/Visibility.swift -o build/visibility
build/visibility "$@"
/usr/bin/xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 -Osize \
    -module-cache-path "$PWD/build/Modules" Sources/{Model,Tokens,ClaudeTokens}.swift \
    Tests/TokenTests.swift Tests/ClaudeTokenTests.swift -o build/tokens
build/tokens "$@"
