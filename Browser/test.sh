#!/bin/bash
# Run from a Terminal only. Local protocol tests never contact Gemini.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/Modules
platform=(-swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path "$PWD/build/Modules")
usage=(Sources/Model.swift Sources/UsageSchedule.swift Sources/ChromeUsage.swift)
node Tests/meter.mjs
node Tests/plans.mjs
node Tests/turns.mjs
node Tests/worker.mjs
/usr/bin/xcrun swiftc "${platform[@]}" Sources/{Model,Clients,Codex,UsageSchedule}.swift Tests/UsageTiming.swift -lsqlite3 -o build/usage-timing
build/usage-timing
/usr/bin/xcrun swiftc "${platform[@]}" "${usage[@]}" Tests/UsageClient.swift -o build/link-check
/usr/bin/xcrun swiftc "${platform[@]}" "${usage[@]}" Tests/LiveTask.swift -o build/live-task
bash Browser/build.sh
bash Tests/Installer.sh
/usr/bin/python3 Tests/native.py --client

