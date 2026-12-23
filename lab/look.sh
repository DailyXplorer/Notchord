#!/bin/bash
# Lab: pictures of titles that are hard to lay out.
. "$(dirname "$0")/lib.sh"
swiftc -O lab/texture.swift -o "$T/texture" 2>&1 | grep error; "$T/texture"
away; open "$APP"; sleep 1.5
for mode in arabic mixed long multiline newline; do
  "$F" $mode 8 >/dev/null 2>&1 & w=$!; sleep 3.2; "$P" move $MX 8; sleep 1.4; shot "look-$mode"
  if [ $mode = long ]; then "$P" right $((MX-60)) 60; sleep 0.8; "$P" windows; screencapture -x -t jpg "$out/look-menu.jpg"; "$P" key 53; fi
  away; wait $w; sleep 2
done
finish
