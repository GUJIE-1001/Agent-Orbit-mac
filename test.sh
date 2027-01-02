#!/bin/bash
# The default suite uses fixtures. Pass --local only when you intend to
# inspect this Mac. See docs/Development.md for relay and Accessibility tests.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/Modules
clients=(Sources/{Model,Codex,CodexReply,Clients,GeminiUsage,Antigravity,VisibleStatus,Permission}.swift)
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
    -module-cache-path "$PWD/build/Modules" Sources/{Model,PlanModels,APIRates,Tokens,ClaudeTokens,OutputRate,ProviderTurn}.swift \
    Tests/TokenTests.swift Tests/ClaudeTokenTests.swift -o build/tokens
build/tokens "$@"
/usr/bin/xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 -D ORBIT_TASK_TEST \
    -module-cache-path "$PWD/build/Modules" Tools/orbit-task.swift -o build/orbit-task-test
/usr/bin/xcrun clang -target arm64-apple-macosx14.0 -Os -c Sources/ZstdReader.c -o "build/test-zstd.o"
/usr/bin/xcrun swiftc -D ORBIT_TASK_TEST -import-objc-header Sources/ZstdReader.h "build/test-zstd.o" -swift-version 5 -target arm64-apple-macosx14.0 \
    -module-cache-path "$PWD/build/Modules" Sources/{Model,APIRates,Tokens,ClaudeTokens,UsageSchedule,ChromeUsage,ProviderHub,ProviderCompletion,ProviderTurn,ProviderWindows,CodeTurns,DatabaseTurns,KimiWork,ProviderJournal,TaskPort,ServiceInventory,ServiceList}.swift \
    Sources/{Plan,Deep,LocalUsage}*.swift Sources/{CodeActivity,NativeFacts,ModelPricing,UsageReview}.swift Tests/{CodeActivity,UsageReview,NativeFacts,LocalFacts}Tests.swift Tests/{DeepTests,DeepStatementTests,LocalUsageTests,PlanFetchTests,ProviderTests,ProviderCompletionTests,CodeTurnsTests,DatabaseTurnsTests,ProviderJournalTests,ProviderWindowTests,TaskPortTests,ServiceInventoryTests}.swift \
    -lsqlite3 -o build/providers
build/providers "$@"

/usr/bin/xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path "$PWD/build/Modules" Sources/RankingStore.swift Tests/RankingTests.swift -o build/rank-tests
build/rank-tests
