#!/bin/bash
# Run from a Terminal only. Local protocol tests never contact Gemini.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
platform=(-swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path /private/tmp/AgentIsland-modules)
usage=(Sources/Model.swift Sources/UsageSchedule.swift Sources/ChromeUsage.swift)
node Tests/meter.mjs
node Tests/worker.mjs
/usr/bin/xcrun swiftc "${platform[@]}" Sources/{Model,Clients,Codex,UsageSchedule}.swift Tests/UsageTiming.swift -lsqlite3 -o build/usage-timing
build/usage-timing
/usr/bin/xcrun swiftc "${platform[@]}" "${usage[@]}" Tests/UsageClient.swift -o build/link-check
/usr/bin/xcrun swiftc "${platform[@]}" "${usage[@]}" Tests/LiveTask.swift -o build/live-task
if [[ ! -x build/GeminiLink || Browser/Native/bridge.c -nt build/GeminiLink ]]; then bash Browser/build.sh; fi
/usr/bin/python3 Tests/native.py --client

