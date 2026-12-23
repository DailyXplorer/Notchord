#!/bin/bash
# Lab: situations that left the panel wrong, or could.
. "$(dirname "$0")/lib.sh"
away
echo "== two copies started together"
cp -R "$APP" "$T/Other.app"; one=0
for i in $(seq 12); do open -n "$APP" & open -n "$T/Other.app" & wait $!; sleep 1.6; [ "$(pgrep -x Notchord | wc -l | tr -d ' ')" = 1 ] && one=$((one+1)); pkill -x Notchord; sleep 0.4; done
expect "one copy survives each time" "$one" 12
echo "== environment"
PERL5OPT=-MDoesNotExist PERL5LIB=/nowhere open "$APP"; sleep 2.5; expect "bridge runs whatever PERL5OPT says" "$(pgrep -f 'DynaLoader;' | wc -l | tr -d ' ')" 1; pkill -x Notchord; sleep 0.5
open "$APP"; sleep 1.5
for mode in long multiline; do
  "$F" $mode 6 >/dev/null 2>&1 & w=$!; sleep 3.2; "$P" move $MX 8; sleep 1.5; shot "title-$mode"; away; wait $w; sleep 2
done
echo "== display change that leaves the pointer outside"
"$F" plain 50 > /dev/null 2>&1 & fp=$!; sleep 3
"$P" move $MX 8; sleep 1.2; expect "expanded" "$(height)" 177
"$P" setmode 1920 1080 5 & w=$!; sleep 3.5; expect "collapses when the display changes" "$(height)" 31; wait $w; sleep 1; away; sleep 1
echo "== bridge that dies after each report"
end=$((SECONDS+20)); n=0
while [ $SECONDS -lt $end ]; do p=$(pgrep -f 'DynaLoader;' | head -1); if [ -n "$p" ] && [ "$p" != "$last" ]; then sleep 0.5; kill -9 $p; last=$p; n=$((n+1)); fi; sleep 0.1; done
echo "     restarts in 20 s: $n"; expect "restarts slow down" "$([ $n -le 6 ] && echo yes)" yes
kill $fp
finish
