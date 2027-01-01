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
/usr/bin/plutil -replace version -string 1.1.2 "$bridge/manifest.json"
/usr/bin/plutil -convert json "$bridge/manifest.json"
sed -i '' 's/Agent Orbit/Agent Island/g' "$bridge/manifest.json"
rm -r "$bridge/icons"
rm "$bridge/plans.js" "$bridge/turns.js"
echo old > "$bridge/meter.js"
run_install
run_install
test "$(cat "$root/other" "$bridge/other")" = keepkeep
cmp "$src/GeminiBridge/manifest.json" "$bridge/manifest.json"
cmp "$src/GeminiBridge/meter.js" "$bridge/meter.js"
cmp "$src/GeminiBridge/plans.js" "$bridge/plans.js"
cmp "$src/GeminiBridge/turns.js" "$bridge/turns.js"
diff -r "$src/GeminiBridge/icons" "$bridge/icons"
echo 'PASS upgrade and repeat install preserve unrelated files'
/usr/bin/plutil -replace version -string 1.4.3 "$bridge/manifest.json"
/usr/bin/plutil -convert json "$bridge/manifest.json"
for item in deep.js deep-frame.js deep-page.js; do printf old > "$bridge/$item"; done
ln -s "$bridge/other" "$bridge/deep-frame.html"
if run_install >/dev/null; then exit 1; fi
test "$(cat "$bridge/deep.js" "$bridge/other")" = oldkeep
mv "$bridge/deep-frame.html" "$stage/legacy-link"
printf old > "$bridge/deep-frame.html"
run_install
for item in deep.js deep-frame.js deep-page.js deep-frame.html; do test ! -e "$bridge/$item"; done
test "$(cat "$bridge/other")" = keep
echo 'PASS 1.4.3 upgrade removes obsolete scripts, rolls back unsafe links and preserves unrelated files'
echo original > "$bridge/meter.js"
mv "$bridge/worker.js" "$stage/original"
ln -s "$stage/original" "$bridge/worker.js"
if run_install >/dev/null; then exit 1; fi
cmp "$src/GeminiBridge/worker.js" "$stage/original"
test "$(cat "$bridge/meter.js")" = original
echo 'PASS symlink refused, partial upgrade rolled back'
rm "$bridge/worker.js"
mv "$stage/original" "$bridge/worker.js"
/usr/bin/plutil -replace version -string 99.0.0 "$bridge/manifest.json"
/usr/bin/plutil -convert json "$bridge/manifest.json"
if run_install >/dev/null; then exit 1; fi
test "$(cat "$bridge/meter.js")" = original
echo 'PASS newer version protected'
