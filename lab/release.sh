#!/bin/bash
# Lab: install the published release like a user who follows the README, then run the whole path with it.
export APP=/Applications/Notchord.app
cd "$(dirname "$0")/.."; . lab/lib.sh
mkdir "$T/dl"; zip=https://github.com/DailyXplorer/Notchord/releases/latest/download/Notchord.zip
# The release workflow can still be building the zip.
for i in $(seq 40); do curl -fsSL "$zip" -o "$T/dl/Notchord.zip" 2>/dev/null && break; sleep 15; done
[ -s "$T/dl/Notchord.zip" ] || { echo "FAIL no download"; exit 1; }
shasum -a 256 "$T/dl/Notchord.zip"
xattr -w com.apple.quarantine "0083;$(printf %x "$(date +%s)");Safari;" "$T/dl/Notchord.zip"
open -a "Archive Utility" "$T/dl/Notchord.zip"; for i in $(seq 20); do [ -d "$T/dl/Notchord.app" ] && break; sleep 0.5; done; sleep 1; pkill -x "Archive Utility"
mv "$T/dl/Notchord.app" /Applications/; expect "macOS marks the download" "$(xattr -p com.apple.quarantine "$APP" >/dev/null 2>&1 && echo yes)" yes
xattr -dr com.apple.quarantine /Applications/Notchord.app; expect "the README command succeeds" $? 0
expect "no mark remains" "$(xattr -r "$APP" | grep -c quarantine)" 0
codesign --verify --deep --strict "$APP"; expect "the signature holds" $? 0
lipo "$APP/Contents/MacOS/Notchord" -verify_arch arm64 x86_64; expect "both architectures" $? 0
lipo "$APP/Contents/Frameworks/libNowPlayingBridge.dylib" -verify_arch arm64 x86_64; expect "both architectures in the bridge" $? 0
expect "version" "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")" 1.0.0
expect "minimum system" "$(vtool -show-build "$APP/Contents/MacOS/Notchord" | awk '/minos/{print $2}' | sort -u)" 14.0
[ "$bad" = 0 ] || exit 1
exec ./lab/e2e.sh
