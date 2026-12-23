#!/bin/bash
# Lab: exercise the real app on a macOS runner.
cd "$(dirname "$0")/.."
out="$RUNNER_TEMP/shots"; mkdir -p "$out"
P="$RUNNER_TEMP/probe"
swiftc -O lab/probe.swift -o "$P" 2>&1 | grep error
swiftc -O -parse-as-library scripts/fake-player.swift -o "$RUNNER_TEMP/fake" 2>&1 | grep error
swiftc -O lab/exp.swift -o "$RUNNER_TEMP/exp" 2>&1 | grep error
clang -fobjc-arc -framework Foundation lab/json.m -o "$RUNNER_TEMP/json" && "$RUNNER_TEMP/json"
"$RUNNER_TEMP/exp"
"$P" info
echo "== env through open"
PERL5OPT=-MDoesNotExist open dist/Notchord.app; sleep 4
pgrep -fl "Notchord|main::bridge" | cut -c1-120
ps eww -ax -o pid,command | grep "MacOS/Notchord" | grep -o "PERL5OPT=[^ ]*"
pkill -x Notchord; sleep 1
echo "== normal launch"
open dist/Notchord.app; sleep 2
"$RUNNER_TEMP/fake" 170 600 > "$RUNNER_TEMP/fake.log" 2>&1 &
sleep 5
pgrep -fl "Notchord|perl" | cut -c1-100
shot() { screencapture -x -R "$((MX-330)),0,660,420" "$out/$1.png"; }
W=$("$P" info | sed -n 's/^screen (0.0, 0.0, \([0-9]*\).*/\1/p'); MX=$((W/2)); echo "width $W"
state() { echo "-- $1"; "$P" windows; shot "$1"; }
"$P" move $((MX-300)) 400; sleep 1; state 01-compact
"$P" move $MX 8; sleep 1.5; state 02-hover
"$P" right $((MX-100)) 100; sleep 1; state 03-menu
"$P" move $((MX+320)) 380; sleep 0.5; "$P" key 53; sleep 1.5; state 04-menu-closed-pointer-outside
"$P" move $MX 8; sleep 1; "$P" move $((MX+320)) 390; sleep 1.5; state 05-left-normally
"$P" move $MX 8; sleep 1.5; "$P" ctrlclick $((MX-20)) 60; sleep 1; state 06-ctrlclick; "$P" key 53; sleep 0.5
"$P" move $((MX+320)) 380; sleep 1.5
echo "== display mode change while expanded"
"$P" modes | sort -u | head -20
"$P" move $MX 8; sleep 1.5; state 07-before-mode
"$P" setmode 1280 720 6 & sleep 3; "$P" windows; "$P" info | grep ^screen; screencapture -x "$out/08-mode.png"; wait %2 2>/dev/null; sleep 5
state 09-after-mode
cat "$RUNNER_TEMP/fake.log"
log show --last 4m --predicate 'process == "Notchord"' --style compact 2>/dev/null | grep -iE "error|fault|exception" | head -20
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | head
true
