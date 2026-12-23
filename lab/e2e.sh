#!/bin/bash
# Lab: the whole path from a real player through macOS to the panel and back.
. "$(dirname "$0")/lib.sh"
log="$T/fake.log"
away; open "$APP"; sleep 1.5
expect "nothing playing, no panel" "$(height)" ""
"$FAKE" 100 600 > "$log" 2>&1 & fp=$!; sleep 3
expect "compact" "$(height)" 31
"$P" move $MX 8; sleep 1.2; expect "expanded on hover" "$(height)" 177; shot e2e-expanded
"$P" click $MX 148; sleep 0.8; expect "pause reaches the player" "$(tail -1 "$log")" "got pause"; shot e2e-paused
"$P" click $MX 148; sleep 0.8; expect "play reaches the player" "$(tail -1 "$log")" "got play"
"$P" click $((MX+64)) 148; sleep 0.8; expect "next" "$(tail -1 "$log")" "got next"
"$P" click $((MX-64)) 148; sleep 0.8; expect "previous" "$(tail -1 "$log")" "got previous"
"$P" click $MX 111; sleep 0.8; s=$(tail -1 "$log"); expect "seek to the middle" "${s% *}" "got seek"; echo "     $s"; shot e2e-seek
away; sleep 1.5; expect "compact after leaving" "$(height)" 31
"$P" move $MX 8; sleep 0.05; away; sleep 0.8; expect "crossing the notch does not open it" "$(height)" 31
"$P" move $MX 8; sleep 1.2; "$P" right $((MX-60)) 60; sleep 0.8; expect "right-click menu" "$("$P" windows | wc -l | tr -d ' ')" 2; shot e2e-menu 330; "$P" key 53; sleep 0.5
"$P" ctrlclick $((MX-60)) 60; sleep 0.8; expect "control-click menu" "$("$P" windows | wc -l | tr -d ' ')" 2; "$P" key 53; sleep 0.5
n=$(wc -l < "$log"); "$P" ctrlclick $MX 148; sleep 0.8; expect "control-click on pause opens the menu" "$("$P" windows | wc -l | tr -d ' ')" 2; "$P" key 53; sleep 0.8; expect "and sends nothing" "$(wc -l < "$log")" "$n"
away; sleep 1.5
pkill -f 'DynaLoader;'; sleep 4; expect "back after the bridge quits" "$(height)" 31
"$P" move $MX 8; sleep 1.2; "$P" click $MX 148; sleep 0.8; expect "commands after a restart" "$(tail -1 "$log")" "got pause"; "$P" click $MX 148; away; sleep 1
kill $fp; sleep 4; expect "panel leaves with the player" "$(height)" ""
kill $(pgrep -x Notchord); sleep 1; expect "no orphan bridge" "$(pgrep -f 'DynaLoader;' | wc -l | tr -d ' ')" 0
finish
