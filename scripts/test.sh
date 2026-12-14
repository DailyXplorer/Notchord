#!/usr/bin/env bash
# SwiftPM skips the bridge that Perl loads. Test it separately with simulated responses to avoid
# controlling the Mac's active player.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
temp="$(mktemp -d)"
trap 'rm -f "$temp/bridge-tests"; rmdir "$temp"' EXIT
xcrun clang -Wall -Werror -fobjc-arc -framework Foundation \
  Tests/NowPlayingBridgeTests/main.m -o "$temp/bridge-tests"
"$temp/bridge-tests"
swift test "$@"
