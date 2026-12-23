#!/bin/bash
# Lab: which step makes the next click miss: a menu, a Control-click, or a bridge restart?
. "$(dirname "$0")/lib.sh"
log="$T/fake.log"
away; open "$APP"; sleep 1.5; "$FAKE" 160 600 > "$log" 2>&1 & fp=$!; sleep 4.5
try() { n=$(wc -l < "$log"); away; sleep 1; "$P" move $MX 8; sleep 1.2; h=$(height); "$P" click $MX 148; sleep 0.8; w=$("$P" windows | wc -l | tr -d ' ')
  expect "$1 (height before the click $h, windows after $w)" "$(tail -n +$((n+1)) "$log" | head -1 | cut -c1-6)" "got pa"; [ "$w" = 2 ] && { shot "after-$1" 330; "$P" key 53; }; "$P" click $MX 148; sleep 0.8; tail -1 "$log"; }
open_menu() { "$P" move $MX 8; sleep 1.2; "$P" $1 $((MX-60)) 60; sleep 0.8; "$P" key 53; sleep 0.5; }
restart() { pkill -f 'DynaLoader;'; sleep 4; }
try plain
open_menu right; try right-click
open_menu ctrlclick; try control-click
restart; try restart
open_menu right; away; sleep 1.5; restart; try right-click-restart
open_menu ctrlclick; away; sleep 1.5; restart; try control-click-restart
restart; try restart-again
kill $fp; finish
