#!/usr/bin/env bash
# SwiftPM ne compile pas le pont chargé par perl. Le test Objective-C exécute
# ce même code avec des réponses simulées, sans piloter le lecteur du Mac.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
temp="$(mktemp -d)"
trap 'rm -f "$temp/bridge-tests"; rmdir "$temp"' EXIT
xcrun clang -Wall -Werror -fobjc-arc -framework Foundation \
  Tests/NowPlayingBridgeTests/main.m -o "$temp/bridge-tests"
"$temp/bridge-tests"
swift test "$@"
