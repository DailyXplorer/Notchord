#!/bin/bash
# Lab: titles that need care, in the real app.
. "$(dirname "$0")/lib.sh"
away; open "$APP"; sleep 1.5
for mode in arabic arabic-english english-arabic indented newline long multiline; do
  "$F" $mode 9 >/dev/null 2>&1 & w=$!; sleep 3.2; "$P" move $MX 8; sleep 1.5; shot "title-$mode"; sleep 3; shot "title-$mode-later"; away; wait $w; sleep 2
done
finish
