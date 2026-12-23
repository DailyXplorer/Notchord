#!/usr/bin/env bash
# Build Notchord, install it in /Applications, and launch it.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILT="$ROOT_DIR/dist/Notchord.app"
INSTALLED="/Applications/Notchord.app"

is_notchord() {
  [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null)" == "com.local.notchord" ]]
}

# Print the process of each running copy, whichever folder the user opened it from. A copy opened from
# /Applications still runs after the user deletes the app there.
running_copies() {
  local pid path bundle
  while read -r pid path; do
    bundle="${path%/Contents/MacOS/Notchord}"
    if [[ "$bundle" == "$INSTALLED" ]] || { [[ "$bundle" != "$path" ]] && is_notchord "$bundle"; }; then
      echo "$pid"
    fi
  done < <(ps -axww -o pid=,comm=)
}

# Never stop or remove a different app with the same name.
if [[ -e "$INSTALLED" || -L "$INSTALLED" ]]; then
  if [[ -L "$INSTALLED" ]] || ! is_notchord "$INSTALLED"; then
    echo "Cannot install Notchord. Another app already exists at $INSTALLED." >&2
    exit 1
  fi
fi

"$ROOT_DIR/scripts/build-app.sh"

# Stage and verify the replacement on the destination volume so renames stay on one filesystem.
stage="$(mktemp -d "/Applications/.notchord.XXXXXXXX")"
cleanup() {
  if [[ -d "$stage/previous" && ! -e "$INSTALLED" ]]; then
    mv "$stage/previous" "$INSTALLED" || return
  fi
  rm -rf "$stage"
}
trap cleanup EXIT
ditto "$BUILT" "$stage/Notchord.app"
codesign --verify --deep --strict "$stage/Notchord.app"

# The new copy would quit at launch if another one were still running.
for pid in $(running_copies); do
  kill "$pid" 2>/dev/null || true
  for _ in {1..20}; do
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.1
  done
  if kill -0 "$pid" 2>/dev/null; then
    echo "Notchord is still running. Installation canceled." >&2
    exit 1
  fi
done
if [[ -d "$INSTALLED" ]]; then mv "$INSTALLED" "$stage/previous"; fi
mv "$stage/Notchord.app" "$INSTALLED"
if ! open "$INSTALLED"; then
  mv "$INSTALLED" "$stage/Notchord.app"
  exit 1
fi

# Leave one copy for Spotlight and login items.
rm -rf "$BUILT"
sleep 2
if [[ -z "$(running_copies)" ]]; then
  echo "Notchord is installed in $INSTALLED, but it quit at launch. Quit any other copy, then open it." >&2
  exit 1
fi
echo "Installed and launched: $INSTALLED"
