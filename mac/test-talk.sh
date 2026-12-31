#!/bin/bash
# Talking over Claude's reply: what must interrupt it, and what must not. Silent; uses a little of your plan.
cd "$(dirname "$0")"; B="$PWD/build/Hey Claude.app/Contents/MacOS/HeyClaude"; T=$(mktemp -d); cd "$T"
mk(){ say -v "$2" -o $1.wav --file-format=WAVE --data-format=LEF32@16000 "$3"; }
mk ask Samantha "Hey Claude, repeat exactly this. The river was calm that morning, and the old boat drifted slowly past the village. Nobody noticed it at first. The bakery had just opened, and warm bread filled the air."
n=0; t(){ n=$((n+1)); mk c$n "$2" "$3"; echo "$1|$3" > c$n.txt; "$B" --sim --speak --silent idle:ask.wav speaking:c$n.wav > c$n.log 2>&1 & }
t cut Daniel "What is the capital of France?"
t cut Karen "Actually, tell me what two plus two is."
t cut Samantha "Wait. [[slnc 1500]] What is three plus three?"
t cut Daniel "The river was calm. Never mind that, what is five plus five?"
t cut Karen "Okay, that's enough."
t go Daniel "Mm hmm. Yeah."
t go Samantha "The river was calm that morning, and the old boat drifted."
t go Karen "Oh wow, okay."
wait
bad=0; for i in $(seq 1 $n); do IFS='|' read want s < c$i.txt
# cut = the reply never finished being spoken
got=go; awk '/ play c/{p=1} p&&/ interrupted |phase idle/{print; exit}' c$i.log | grep -q interrupted && got=cut
awk '/ play c/{t=$1} t&&/phase idle/{if($1-t<3.5) print "x"; exit}' c$i.log | grep -q x && got=cut
[ $got = $want ] && r=ok || { r=WRONG; bad=$((bad+1)); }
echo "$r $got  $s"; awk '/ play c/{p=$1} / clip-end/&&p&&!e{e=$1} / interrupted /&&p{printf "     cut in %.1fs after they began\n",$1-p}' c$i.log
grep -E " send | done " c$i.log | tail -n +3 | cut -d' ' -f2- | cut -c1-110 | sed 's/^/     /'; done; echo "$bad wrong of $n"; echo "$T"
