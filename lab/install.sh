#!/bin/bash
# Lab: install over running copies, then handle the zip like a download.
. "$(dirname "$0")/lib.sh"
running() { ps -axww -o comm= | grep 'MacOS/Notchord$'; }
export NOTCHORD_SIGN_IDENTITY=-
lipo dist/Notchord.app/Contents/MacOS/Notchord -verify_arch arm64 x86_64; expect "both architectures" $? 0
echo "== as a download"
mkdir "$T/dl"; ditto -c -k --keepParent dist/Notchord.app "$T/dl/Notchord.zip"; ls -lh "$T/dl"; spctl --status
xattr -w com.apple.quarantine "0083;$(printf %x "$(date +%s)");Safari;" "$T/dl/Notchord.zip"
open -a "Archive Utility" "$T/dl/Notchord.zip"; sleep 5; ls "$T/dl"; xattr -r "$T/dl/Notchord.app" | head -3
[ -d "$T/dl/Notchord.app" ] || { ditto -x -k "$T/dl/Notchord.zip" "$T/dl"; xattr -r -w com.apple.quarantine "0083;$(printf %x "$(date +%s)");Safari;" "$T/dl/Notchord.app"; }
mv "$T/dl/Notchord.app" /Applications/; codesign --verify --deep --strict /Applications/Notchord.app && echo "signature holds"
spctl -a -vv /Applications/Notchord.app
open /Applications/Notchord.app & o=$!; sleep 6; echo "with quarantine: app [$(running)] bridge $(pgrep -f 'DynaLoader;' | wc -l)"; shot quarantine 700; kill $o 2>/dev/null; pkill -x Notchord; pkill -x CoreServicesUIAgent; sleep 1
xattr -dr com.apple.quarantine /Applications/Notchord.app; open /Applications/Notchord.app; sleep 3
expect "runs after the documented command" "$(running)" /Applications/Notchord.app/Contents/MacOS/Notchord
expect "its bridge runs" "$(pgrep -f 'DynaLoader;' | wc -l | tr -d ' ')" 1
arch -x86_64 /usr/bin/true && { pkill -x Notchord; sleep 1; arch -x86_64 /Applications/Notchord.app/Contents/MacOS/Notchord & sleep 4; ps -axww -o pid,comm | grep -E 'Notchord$|perl'; }
pkill -x Notchord; rm -rf /Applications/Notchord.app; sleep 1
echo "== install.sh from a long path, through a link, over a copy that runs from dist"
long="$T/a folder with a name that is long enough for ps to cut the path of the app"; ditto . "$long"; ln -s "$long" "$T/link"
open "$long/dist/Notchord.app"; sleep 2; running
"$T/link/scripts/install.sh" | tail -2; sleep 3
expect "only the installed copy runs" "$(running)" /Applications/Notchord.app/Contents/MacOS/Notchord
expect "no copy is left in dist" "$(ls "$long/dist" | wc -l | tr -d ' ')" 0
echo "== install.sh over a copy that runs from another folder, then over the installed copy"
pkill -x Notchord; sleep 1; ditto /Applications/Notchord.app "$T/Downloads/Notchord.app"; open "$T/Downloads/Notchord.app"; sleep 2; running
"$T/link/scripts/install.sh" | tail -1; sleep 1; expect "the other copy is gone" "$(running)" /Applications/Notchord.app/Contents/MacOS/Notchord
old=$(pgrep -x Notchord); "$T/link/scripts/install.sh" | tail -1; sleep 3
expect "only the new copy runs" "$(running)" /Applications/Notchord.app/Contents/MacOS/Notchord
expect "the process is new" "$([ "$(pgrep -x Notchord)" != "$old" ] && echo yes)" yes
echo "== install.sh after the running app was deleted"
old=$(pgrep -x Notchord); rm -rf /Applications/Notchord.app; "$T/link/scripts/install.sh" | tail -1; sleep 1
expect "only the new copy runs after a deletion" "$(running)" /Applications/Notchord.app/Contents/MacOS/Notchord
expect "the deleted copy is gone" "$([ "$(pgrep -x Notchord)" != "$old" ] && echo yes)" yes
finish
