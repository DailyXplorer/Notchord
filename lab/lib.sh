cd "$(dirname "${BASH_SOURCE[0]}")/.."
T="$RUNNER_TEMP"; out="$T/shots"; mkdir -p "$out"; P="$T/probe"; F="$T/player"; FAKE="$T/fake"
swiftc -O lab/probe.swift -o "$P" 2>&1 | grep error
swiftc -O lab/player.swift -o "$F" 2>&1 | grep error
swiftc -O -parse-as-library scripts/fake-player.swift -o "$FAKE" 2>&1 | grep error
W=$("$P" info | sed -n 's/^screen (0.0, 0.0, \([0-9]*\).*/\1/p'); MX=$((W/2)); APP="$PWD/dist/Notchord.app"
shot() { screencapture -x -t jpg -R "$((MX-330)),0,660,${2:-240}" "$out/$1.jpg"; }
height() { "$P" windows | sed -n 's/.*layer=102 .*h=\([0-9]*\).*/\1/p' | head -1; }
bad=0
expect() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', expected '$3'"; bad=$((bad+1)); fi; }
away() { "$P" move $((MX+320)) 500; }
finish() { for f in "$out"/*.jpg; do [ -e "$f" ] && echo "SHOT $(basename "$f") $(base64 -i "$f" | tr -d '\n')"; done; echo "failures: $bad"; exit $bad; }
