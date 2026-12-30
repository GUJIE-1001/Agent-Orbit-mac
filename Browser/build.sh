#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
id="$(cat Browser/Native/extension-id.txt)"
/usr/bin/xcrun clang -Os -Wall -Wextra -Werror -target arm64-apple-macosx14.0 -DEXTENSION_ID="\"$id\"" Browser/Native/bridge.c -o build/GeminiLink
/usr/bin/codesign --force --sign - --timestamp=none build/GeminiLink
/usr/bin/codesign --verify --strict build/GeminiLink
/usr/bin/python3 -m json.tool Browser/GeminiBridge/manifest.json >/dev/null
/usr/bin/du -h build/GeminiLink Browser/GeminiBridge
