#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage="$(mktemp -d "$PWD/build/.test-installer.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
ditto -x -k build/Agent-Orbit-Gemini-macOS-arm64.zip "$stage"
app="$stage/Agent Orbit Gemini.app"
codesign --verify --strict --deep "$app"
src="$app/Contents/Resources"
xcrun swiftc -D VERIFY -module-cache-path "$PWD/build/Modules" Browser/Installer.swift -o "$stage/test"
support="$stage/Application Support"
root="$support/Agent Island"
bridge="$root/GeminiBridge"
run_install() { "$stage/test" "$src" "$support"; }
run_install
diff -r Browser/GeminiBridge "$bridge"
codesign --verify --strict "$root/GeminiLink"
echo 'PASS fresh install from the signed ZIP contents'
printf keep > "$root/other"
printf keep > "$bridge/other"
sed -i '' -e 's/1\.1\.3/1.1.2/g' -e 's/Agent Orbit/Agent Island/g' "$bridge/manifest.json"
rm -r "$bridge/icons"
echo old > "$bridge/meter.js"
run_install
run_install
test "$(cat "$root/other" "$bridge/other")" = keepkeep
cmp "$src/GeminiBridge/manifest.json" "$bridge/manifest.json"
cmp "$src/GeminiBridge/meter.js" "$bridge/meter.js"
diff -r "$src/GeminiBridge/icons" "$bridge/icons"
echo 'PASS upgrade and repeat install preserve unrelated files'
echo original > "$bridge/meter.js"
mv "$bridge/worker.js" "$stage/original"
ln -s "$stage/original" "$bridge/worker.js"
if run_install >/dev/null; then exit 1; fi
cmp "$src/GeminiBridge/worker.js" "$stage/original"
test "$(cat "$bridge/meter.js")" = original
echo 'PASS symlink refused, partial upgrade rolled back'
rm "$bridge/worker.js"
mv "$stage/original" "$bridge/worker.js"
sed -i '' 's/1\.1\.3/99.0.0/g' "$bridge/manifest.json"
if run_install >/dev/null; then exit 1; fi
test "$(cat "$bridge/meter.js")" = original
echo 'PASS newer version protected'
