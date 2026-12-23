#!/usr/bin/env bash
# Build Notchord, install it in /Applications, and launch it.
set -euo pipefail

# Resolve symbolic links, because ps reports the real path of a running copy.
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
BUILT="$ROOT_DIR/dist/Notchord.app"
INSTALLED="/Applications/Notchord.app"

# Never stop or remove a different app with the same name.
if [[ -e "$INSTALLED" || -L "$INSTALLED" ]]; then
  identifier="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$INSTALLED/Contents/Info.plist" 2>/dev/null || true)"
  if [[ -L "$INSTALLED" || "$identifier" != "com.local.notchord" ]]; then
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

# The new copy quits at launch if another one is running, including one opened from dist.
while read -r pid path; do
  if [[ "$path" == "$INSTALLED/Contents/MacOS/Notchord" || "$path" == "$BUILT/Contents/MacOS/Notchord" ]]; then
    kill "$pid" 2>/dev/null || true
    for _ in {1..20}; do
      kill -0 "$pid" 2>/dev/null || break
      sleep 0.1
    done
    if kill -0 "$pid" 2>/dev/null; then
      echo "Notchord is still running. Installation canceled." >&2
      exit 1
    fi
  fi
done < <(ps -axww -o pid=,comm=)
if [[ -d "$INSTALLED" ]]; then mv "$INSTALLED" "$stage/previous"; fi
mv "$stage/Notchord.app" "$INSTALLED"
if ! open "$INSTALLED"; then
  mv "$INSTALLED" "$stage/Notchord.app"
  exit 1
fi

# Leave one copy for Spotlight and login items.
rm -rf "$BUILT"
echo "Installed and launched: $INSTALLED"
