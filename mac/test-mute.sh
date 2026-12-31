#!/bin/bash
# Mute mode: what turns it on and off, and that nothing else gets a reaction in between. Silent; uses a little of your plan.
cd "$(dirname "$0")"; B="$PWD/build/Hey Claude.app/Contents/MacOS/HeyClaude"
"$B" --mutes <<'X'
mute|Mute mode.
mute|Claude mute.
mute|Claude, mute mode.
mute|Hey, Claude, go into mute mode please.
mute|Claude Nude.
mute|Claude moved.
mute|Mute yourself, Claude.
mute|Claude, go on mute.
unmute|Claude, unmute.
unmute|Claude unmewed.
unmute|Clod, unmuse.
unmute|Hey Claude, please unmute.
unmute|Claude and nude.
unmute|Claude, on mute, wait, Claude unmute.
unmute|Unmute Claude.
no|Claude, mute the TV.
no|Mute the music.
no|He moved.
no|Unmute.
no|Can you hear me? You're on mute.
no|I put Claude on mute mode earlier.
no|Claude and Muse are bands.
no|Claude, what is two plus two?
X
T=$(mktemp -d); cd "$T"; S="Samantha Daniel Karen Moira Rishi"
mk(){ say -v "$2" -o $1.wav --file-format=WAVE --data-format=LEF32@16000 "$3"; }
for v in $S; do mk on-$v $v "Claude, mute."; mk mode-$v $v "Mute mode."; mk off-$v $v "Claude, unmute."; mk ask-$v $v "Hey Claude, what is two plus two?"; done
mk long Samantha "Hey Claude, repeat exactly this. The river was calm that morning, and the old boat drifted slowly past the village. Nobody noticed it at first. The bakery had just opened, and warm bread filled the air."
mk tv Samantha "Can you hear me? You're on mute. I asked Claude to mute the television and then we moved on."
mk work Samantha "Hey Claude, use the shell to wait for fifteen seconds, then tell me the word banana."
mk late Karen "[[slnc 34000]] Claude, unmute."
mk make Samantha "Hey Claude, use the shell to create an empty file called banana in the temporary folder."
mk yes Samantha "Yes."
# In mute: a question must be ignored; after unmuting, the same question must be answered.
for v in $S; do for w in on mode; do "$B" --sim idle:$w-$v.wav muted:ask-$v.wav muted:off-$v.wav followup:ask-$v.wav > $w-$v.log 2>&1 & done; done; wait
"$B" --sim idle:on-Daniel.wav muted:tv.wav muted:ask-Karen.wav > stay.log 2>&1 &
"$B" --sim idle:tv.wav > notme.log 2>&1 &
"$B" --sim --speak --silent idle:long.wav speaking:on-Samantha.wav > over.log 2>&1 &
"$B" --sim --speak --silent idle:long.wav speaking:mode-Daniel.wav > over2.log 2>&1 &
"$B" --sim idle:work.wav working:on-Karen.wav muted:off-Karen.wav > work.log 2>&1 &
"$B" --sim --long idle:work.wav working:on-Karen.wav muted:late.wav > news.log 2>&1 &
"$B" --sim --manual idle:make.wav approval:on-Daniel.wav muted:off-Daniel.wav approval:yes.wav > ok.log 2>&1 &
wait; n=0; bad=0
ck(){ n=$((n+1)); [ "$2" = "$3" ] && echo "ok $1" || { echo "WRONG $1: got '$2', wanted '$3'"; bad=$((bad+1)); }; }
for v in $S; do for w in on mode; do l=$w-$v.log; ck "$v $w" "$(awk '/phase muted/{m=1} /phase speaking/{m=0} m&&/ send /{x++} END{print x+0}' $l) $(grep -c "say I'm back" $l) $(grep -c ' send ' $l) $(grep -c TIMEOUT $l)" "0 1 1 0"; done; done
ck "stays muted" "$(grep -c 'phase muted' stay.log) $(grep -c "I'm back" stay.log) $(grep -c ' send ' stay.log)" "1 0 0"
ck "ordinary talk doesn't mute" "$(grep -c 'phase muted' notme.log)" 0
ck "mute over a reply" "$(tail -3 over.log | grep -c 'SIM OK') $(grep -c 'phase muted' over.log)" "1 1"
ck "mute mode over a reply" "$(grep -c 'phase muted' over2.log)" 1
ck "still working after unmuting" "$(grep -c 'say .*still working' work.log) $(grep -v ' hear ' work.log | sed '1,/say /d' | grep -ci '^banana\|done.*banana')" "1 1"
ck "finished while muted" "$(sed -n '/say .*finished while I was muted/,/phase/p' news.log | grep -ci banana | sed 's/[1-9]/1/')" 1
ck "asks for the OK again after unmuting" "$(awk '/phase muted/{m=1} m&&/phase approval/{y=1} y&&/answer allow/{z=1} END{print m+0,y+0,z+0}' ok.log)" "1 1 1"
echo "$bad wrong of $n"; echo "$T"
