#!/bin/bash
# Tests Claude Code mode by voice, in throwaway folders only.
cd "$(dirname "$0")"; B="$PWD/build/Hey Claude.app/Contents/MacOS/HeyClaude"; T=$(mktemp -d); cd "$T"
for s in A B C; do mkdir -p $s/{beacon,quokka,maple,sundial-os,Almanac,"Coffee Dashboard Source"}; done
mkdir -p clips; mk(){ say -v "$2" -o clips/$1.wav --file-format=WAVE --data-format=LEF32@16000 "$3"; }
printf 'def total(prices):\n    return sum(prices) - 1\n' > A/maple/cart.py
mk on Samantha "Hey Claude, switch to Claude Code mode in maple."
mk fix Samantha "The total function in cart dot pie is off by one. Fix it, and run a quick check."
mk off Samantha "Exit code mode."
mk where Daniel "What is the name of the folder you are working in?"
mk q Daniel "Hey Claude, Claude Code mode in quokka."
mk two Daniel "The fifth one."
mk sent Daniel "Switch to sundial O S."
mk cow Samantha "Hey Claude, open coffee dashboard source in Claude Code."
mk word Samantha "Remember the code word pineapple. Just say okay."
mk word2 Samantha "What was the code word?"
mk talk Daniel "Hey Claude, in one sentence, what is Claude Code mode good for?"
"$B" --sim --long --projects="$T/A" idle:clips/on.wav followup:clips/fix.wav followup:clips/off.wav followup:clips/where.wav >1.log 2>&1 &
"$B" --sim --projects="$T/B" idle:clips/q.wav followup:clips/two.wav followup:clips/sent.wav followup:clips/where.wav >2.log 2>&1 &
"$B" --sim --long --projects="$T/C" idle:clips/cow.wav followup:clips/word.wav followup:clips/off.wav followup:clips/cow.wav followup:clips/word2.wav badsession followup:clips/where.wav >3.log 2>&1 &
for s in D E F; do mkdir -p $s/Almanac $s/maple; done
mk mode Samantha "Hey Claude, Claude Code mode."; mk new Samantha "New project."; mk call Samantha "Let's call it recipe box."
mk hello Samantha "Create a text file called hello that says hello."
mk idea Daniel "Hey Claude, start a new project called water log that keeps a list of what I drink in one small text file."
mk start Samantha "Hey Claude, start a new project."; mk dup Samantha "Let's call it almanac."; mk blue Samantha "No, call it blue lamp."; mk green Daniel "Green tea."
"$B" --sim --long --projects="$T/D" idle:clips/mode.wav followup:clips/new.wav followup:clips/call.wav followup:clips/hello.wav >5.log 2>&1 &
"$B" --sim --long --projects="$T/E" idle:clips/idea.wav >6.log 2>&1 &
"$B" --sim --long --speak --silent --projects="$T/F" idle:clips/start.wav followup:clips/dup.wav followup:clips/green.wav followup:clips/blue.wav followup:clips/where.wav >7.log 2>&1 &
mk app Daniel "Hey Claude, open Claude Code."; mk back Samantha "Can you open the Claude Code app for me?"
"$B" --sim --projects="$T/C" idle:clips/app.wav followup:clips/back.wav >8.log 2>&1 &
"$B" --sim --projects="$T/C" idle:clips/talk.wav >4.log 2>&1 &
wait
for i in 1 2 3 4 5 6 7 8; do echo "=== $i"; grep -E "^[0-9.]+ (send|tool|approval|answer|first|done|mode|say|created|renamed|exists|error|open)|SIM" $i.log | cut -c1-420; done
echo "--- new projects"; find D E F -type f -not -path "*/.git/*"; ls -d D/* E/* F/*; echo "--- cart.py"; cat A/maple/cart.py; echo "$T"
