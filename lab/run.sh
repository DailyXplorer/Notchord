#!/bin/bash
# Lab: exercise the real app on a macOS runner.
cd "$(dirname "$0")/.."
T="$RUNNER_TEMP"; out="$T/shots"; mkdir -p "$out"; P="$T/probe"; F="$T/player"
swiftc -O lab/probe.swift -o "$P" 2>&1 | grep error
swiftc -O lab/player.swift -o "$F" 2>&1 | grep error
LIB="$PWD/dist/Notchord.app/Contents/Frameworks/libNowPlayingBridge.dylib"
L='use DynaLoader; my $lib = DynaLoader::dl_load_file($ARGV[0]) or die; my $e = DynaLoader::dl_find_symbol($lib, "notchord_bridge_main") or die; DynaLoader::dl_install_xsub("main::bridge", $e); main::bridge();'
W=$("$P" info | sed -n 's/^screen (0.0, 0.0, \([0-9]*\).*/\1/p'); MX=$((W/2))
shot() { screencapture -x -t jpg -R "$((MX-330)),0,660,240" "$out/$1.jpg"; }
state() { echo "-- $1"; "$P" windows; shot "$1"; }
for mode in surrogate long multiline big storm; do
  echo "== bridge alone: $mode"
  ( sleep 9 ) | /usr/bin/perl -e "$L" "$LIB" | python3 lab/bridge-log.py > "$T/b.log" &
  b=$!; sleep 0.5; "$F" $mode 7 > /dev/null 2>&1; wait $b
  if [ $mode = storm ]; then echo "lines: $(wc -l < "$T/b.log")"; grep -m1 After "$T/b.log"; head -5 "$T/b.log"; tail -3 "$T/b.log"; else cat "$T/b.log"; fi
done
open dist/Notchord.app; sleep 2
for mode in long multiline surrogate; do
  "$P" move $((MX+320)) 500; "$F" $mode 9 >/dev/null 2>&1 & sleep 4; "$P" move $MX 8; sleep 2; state "title-$mode"; sleep 1.5; state "title-$mode-later"; "$P" move $((MX+320)) 500; wait $!; sleep 2.5
done
echo "== panel appears under a resting pointer"
"$P" move $MX 8; sleep 0.5; "$F" plain 60 > "$T/f.log" 2>&1 & fp=$!; sleep 4; state under-pointer; "$P" move $((MX+3)) 9; sleep 1; state under-pointer-nudged
echo "== cpu"; "$P" move $((MX+320)) 500; sleep 2
for i in 1 2; do ps -axo time,command | grep -E "MacOS/Notchord|DynaLoader;" | grep -v grep | cut -c1-90; sleep 5; done
"$P" move $MX 8; sleep 1; echo expanded; for i in 1 2; do ps -axo time,command | grep -E "MacOS/Notchord" | grep -v grep | cut -c1-90; sleep 5; done
echo "== button held while the session ends"
"$P" move $((MX)) 113; sleep 1; "$P" down; sleep 0.3; kill $fp; sleep 4; echo "ended:"; "$P" windows; "$P" dragto $((MX+320)) 500; "$P" up; sleep 0.5
"$F" plain 60 >/dev/null 2>&1 & fp=$!; sleep 4; echo "new session:"; "$P" windows
"$P" move $MX 8; sleep 1.5; echo "hover:"; "$P" windows; "$P" move $((MX+320)) 500; sleep 1.5; echo "left (should be compact):"; "$P" windows
"$P" click $((MX+320)) 500; "$P" move $MX 8; sleep 1; "$P" move $((MX+320)) 500; sleep 1.5; echo "left again:"; "$P" windows
echo "== display change that leaves the pointer outside"
"$P" move $MX 8; sleep 1.5; "$P" windows; "$P" setmode 1920 1080 9 & sleep 5; "$P" where; "$P" windows; wait $!; sleep 1
"$P" move $((MX+320)) 500; sleep 2; echo "reset:"; "$P" windows
echo "== bridge that dies after each report"
end=$((SECONDS+25)); n=0
while [ $SECONDS -lt $end ]; do p=$(pgrep -f 'DynaLoader;' | head -1); if [ -n "$p" ] && [ "$p" != "$last" ]; then sleep 0.6; kill -9 $p; last=$p; n=$((n+1)); echo "killed $p at $SECONDS"; fi; sleep 0.1; done; echo "restarts in 25 s: $n"
kill $fp
for f in "$out"/*.jpg; do echo "SHOT $(basename "$f") $(base64 -i "$f" | tr -d '\n')"; done
true
