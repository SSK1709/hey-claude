#!/bin/bash
# Wake words by voice: which remarks wake the app, and which must not. Uses a little of your plan.
cd "$(dirname "$0")"; B="$PWD/build/Hey Claude.app/Contents/MacOS/HeyClaude"; T=$(mktemp -d); cd "$T"
n=0; t(){ n=$((n+1)); say -v "$2" -o $n.wav --file-format=WAVE --data-format=LEF32@16000 "$3"; echo "$1|$2|$3" > $n.txt; }
for v in Samantha Daniel Karen; do
t wake $v "Claude, what is two plus two?"
t wake $v "Yo, what is the capital of France?"
t wake $v "Yo. [[slnc 1200]] What is three plus three?"
t wake $v "Good morning Claude, what is five plus one?"
t wake $v "Yo Claude, what is four plus four?"
t quiet $v "Your yoga class is at noon, and you owe me a coffee."
t quiet $v "Your turn to cook tonight."
t quiet $v "Yeah, I think so."
t wake $v "Claude, tell me which day of the week it is."
t quiet $v "You know what, let's just go home."
t quiet $v "I asked Claude about it and he said yo, that's fine. Then we drove for a while and talked about the clouds. Claude was funny."
done
for v in Samantha Daniel Karen Moira Rishi; do
t wake $v "Yo. [[slnc 1500]] What is the capital of Spain?"
t quiet $v "Yeah. [[slnc 1200]] What time is it?"
t quiet $v "You. [[slnc 1200]] Come over here."
t quiet $v "No. [[slnc 1200]] I don't think so."
done
say -v Samantha -o code.wav --file-format=WAVE --data-format=LEF32@16000 "Claude Code mode."
"$B" --sim --projects="$OLDPWD/Sources/.." idle:code.wav > code.log 2>&1 &
for i in $(seq 1 $n); do "$B" --sim idle:$i.wav > $i.log 2>&1 & [ $((i % 11)) = 0 ] && wait; done; wait
bad=0; for i in $(seq 1 $n); do IFS='|' read want v s < $i.txt; got=quiet; grep -q "phase capturing" $i.log && got=wake
[ $got = $want ] && r=ok || { r=WRONG; bad=$((bad+1)); }; echo "$r $got [$v] $s => $(grep ' send ' $i.log | head -1 | cut -d' ' -f3-) => $(grep ' done ' $i.log | head -1 | cut -d' ' -f3- | cut -c1-60)"; done
echo "code mode: $(grep ' say ' code.log | head -1)"; echo "$bad wrong of $n"
