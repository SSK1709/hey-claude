#!/bin/bash
# Plays synthetic speech through the real app and Claude (uses a little of your plan). Takes about 45 seconds.
cd "$(dirname "$0")"; B="$PWD/build/Hey Claude.app/Contents/MacOS/HeyClaude"; T=$(mktemp -d); cd "$T"
mk(){ say -v "$2" -o $1.wav --file-format=WAVE --data-format=LEF32@16000 "$3"; }
mk cap Samantha "Hey Claude, what's the capital of Australia?"
mk pop Samantha "And roughly how many people live there?"
mk file Daniel "Hey Claude, in your current working folder, create a text file called voice test that says hello from my voice."
mk file2 Samantha "Hey Claude, in your current working folder, create a text file called denied test that says hello."
mk yes Daniel "Yes."; mk no Samantha "No, don't."
mk amb Samantha "The cloud looked grey today. I told Claude about it yesterday, and he said hey, that's fine. Okay, let's go."
mk pause Daniel "Hey Claude, tell me the square root of eighty one and [[slnc 1300]] the largest planet in the solar system."
mk long Samantha "Hey Claude, tell me a very long story about a dragon."
mk stop Samantha "Hey Claude, stop."
mk two Daniel "Hey Claude, actually, what is two plus two?"
"$B" --sim idle:cap.wav followup:pop.wav >1.log 2>&1 &
"$B" --sim idle:file.wav approval:yes.wav --manual >2.log 2>&1 &
"$B" --sim idle:file2.wav approval:no.wav --manual >3.log 2>&1 &
"$B" --sim idle:amb.wav idle:pause.wav >4.log 2>&1 &
mk dict Samantha "Hey Claude, reply with only the word received. Here are my notes. The quarterly meeting moved to Thursday at three. [[slnc 600]] Priya is bringing the budget, and Marcus wants to talk about hiring. [[slnc 600]] We still need to book the big room and order lunch for twelve people. [[slnc 600]] After that, we should review the website redesign, because the launch date slipped by two weeks. [[slnc 600]] Finally, somebody has to call the printer about the banners."
mk split Samantha "Hey Claude, what is the capital of France? [[slnc 1300]] And what is the capital of Japan?"
"$B" --sim idle:split.wav >8.log 2>&1 &
mk more Samantha "Hey Claude, create a text file called voice more. [[slnc 480]] Actually no, don't create anything, just tell me what three plus four is."
"$B" --sim idle:more.wav idle:two.wav >9.log 2>&1 &
"$B" --sim idle:dict.wav --raw >6.log 2>&1 &
"$B" --sim idle:cap.wav --noise >7.log 2>&1 &
"$B" --sim idle:long.wav working:stop.wav idle:two.wav >5.log 2>&1 &
wait
rm -f ~/Library/Application\ Support/HeyClaude/workspace/{voice,denied}\ test.txt
for i in 1 2 3 4 5 6 7 8 9; do echo "=== $i"; grep -E "^[0-9.]+ (phase|play|clip-end|early|early-drop|send|tool|approval|answer|first|done)|SIM" $i.log | cut -c1-600; done
echo "slowest pass during long dictation:"; grep pass 6.log | sort -t" " -k7 | awk '{v=$6; sub("ms","",v); if(v+0>m){m=v+0;l=$0}} END{print l}'
