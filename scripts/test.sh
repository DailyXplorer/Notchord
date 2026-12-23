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

# Opening a real menu can end the test process early with exit code 0. Run that test by itself and
# require its result instead of trusting the exit code.
for click in right control; do
  menu_log="$(NOTCHORD_MENU_TEST=$click swift test "$@" --filter rightClickOpensTheAppMenu 2>&1)" || {
    echo "$menu_log" >&2
    exit 1
  }
  if ! grep -q "rightClickOpensTheAppMenu() passed" <<<"$menu_log"; then
    echo "$menu_log" >&2
    echo "The menu test did not finish." >&2
    exit 1
  fi
done
echo "Menu test passed."
