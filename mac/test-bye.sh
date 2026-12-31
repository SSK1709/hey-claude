#!/bin/bash
# Signing off: what must close the bubble at once, and what must not. Silent; uses a little of your plan.
cd "$(dirname "$0")"; B="$PWD/build/Hey Claude.app/Contents/MacOS/HeyClaude"
"$B" --goodbyes <<'X'
clear||That's it, thanks.
clear||Okay, that’s it. Thank you, Claude!
clear||No, that's all for now, thanks.
clear||That'll be all.
clear||Nope, I'm good, thanks so much.
clear||Perfect, that's everything I guess.
clear||That's all I needed, thank you.
clear||Alright, bye.
clear||I'm all set, thanks.
clear|Want me to send it?|No thanks.
clear|Want me to send it?|Okay, that's it, thanks.
clear|Anything else?|Nothing else, thanks.
polite||Thanks!
polite||Great, thank you so much.
polite|Is there anything else I can help with?|Okay, thanks.
no|Want me to send it?|Great, thanks.
no|Want me to send it?|Yes, thanks.
no|Do you mean the blue one?|Yeah, that's it.
no|Sign in, then let me know when you're done.|I'm done.
no||Thanks, now email Sam.
no||That's it for the intro, now write the ending.
no||That's all wrong.
no||Nothing works in this file.
no||Okay.
no||No.
no||Good morning.
no||Thank you note for my aunt.
X
T=$(mktemp -d); cd "$T"
mk(){ say -v "$2" -o $1.wav --file-format=WAVE --data-format=LEF32@16000 "$3"; }
mk ask Samantha "Hey Claude, what is the capital of France?"
mk long Samantha "Hey Claude, repeat exactly this. The river was calm that morning, and the old boat drifted slowly past the village. Nobody noticed it at first. The bakery had just opened, and warm bread filled the air."
n=0; t(){ n=$((n+1)); mk c$n "$4" "$5"; echo "$1|$5" > c$n.txt; "$B" --sim --speak --silent idle:$3.wav $2:c$n.wav > c$n.log 2>&1 & }
t bye followup ask Samantha "That's it, thanks."
t bye followup ask Daniel "Okay, that's all. Thank you, Claude."
t bye followup ask Karen "Thanks."
t bye followup ask Daniel "No, I'm good, thanks."
t bye speaking long Samantha "That's it, thanks."
t go followup ask Karen "Thanks. And what is the capital of Spain?"
wait
bad=0; for i in $(seq 1 $n); do IFS='|' read want s < c$i.txt
got=bye; [ $(grep -c " done " c$i.log) -ge 2 ] && got=go; grep -q TIMEOUT c$i.log && got=stuck
[ $got = $want ] && r=ok || { r=WRONG; bad=$((bad+1)); }
echo "$r $got  $s"
awk '/ play c/{p=1} p&&/ clip-end/{e=$1} p&&/phase idle/{if(e)printf "     closed %.1fs after the clip ended\n",$1-e; exit}' c$i.log
done; echo "$bad wrong of $n"; echo "$T"
