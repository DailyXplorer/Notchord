#!/bin/bash
# Lab: download the published release like a user, then run the whole path with it.
cd "$(dirname "$0")/.."; . lab/lib.sh >/dev/null
rm -rf dist; mkdir dist
curl -fsSL https://github.com/DailyXplorer/Notchord/releases/latest/download/Notchord.zip -o "$T/Notchord.zip" || exit 1
shasum -a 256 "$T/Notchord.zip"; ditto -x -k "$T/Notchord.zip" dist
codesign --verify --deep --strict dist/Notchord.app; expect "the signature holds" $? 0
lipo dist/Notchord.app/Contents/MacOS/Notchord -verify_arch arm64 x86_64; expect "both architectures" $? 0
lipo dist/Notchord.app/Contents/Frameworks/libNowPlayingBridge.dylib -verify_arch arm64 x86_64; expect "both architectures in the bridge" $? 0
expect "version" "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' dist/Notchord.app/Contents/Info.plist)" 1.0.0
expect "minimum system" "$(vtool -show-build dist/Notchord.app/Contents/MacOS/Notchord | awk '/minos/{print $2}' | sort -u)" 14.0
[ "$bad" = 0 ] || exit 1
exec ./lab/e2e.sh
