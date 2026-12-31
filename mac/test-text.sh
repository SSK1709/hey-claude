#!/bin/bash
# The text on screen must follow the voice, and "show me the whole thing" must expand it without stopping the voice.
# Silent; uses a little of your plan.
cd "$(dirname "$0")"; B="$PWD/build/Hey Claude.app/Contents/MacOS/HeyClaude"
"$B" --looks <<'X'
expand|Expand.
expand|Can you expand that please?
expand|Show me the whole thing.
expand|Okay, let me see the full text.
expand|Show all.
expand|Can I see the entire response?
expand|Please show me your full answer.
expand|Hold on. Can you expand?
no|Can you expand on that?
no|Show me the weather.
no|Show me the full list of files.
no|Expand the second point.
less|Show less, please.
close|Close it.
no|Close Safari.
X
T=$(mktemp -d); cd "$T"
mk(){ say -v "$2" -o $1.wav --file-format=WAVE --data-format=LEF32@16000 "$3"; }
mk ask Samantha "Hey Claude, repeat exactly this. The river was calm that morning, and the old boat drifted slowly past the village, carrying three sleepy fishermen and a small brown dog. Nobody noticed it at first. The bakery had just opened, and warm bread filled the air all the way down to the harbor. Then the church bell rang twice, and everybody in the square turned around to look at the water."
mk whole Daniel "Show me the whole thing."; mk wake Karen "Hey Claude, expand that."; mk weather Samantha "Show me something about Spain instead."; mk full Samantha "Let me see the full text."
run(){ "$B" --sim --long --speak --silent "${@:2}" > $1.log 2>&1 & }
run listen idle:ask.wav; run over idle:ask.wav speaking:whole.wav; run wake idle:ask.wav speaking:wake.wav
run other idle:ask.wav speaking:weather.wav; run after idle:ask.wav followup:full.wav
mk next Daniel "What is two plus two?"; run again idle:ask.wav followup:next.wav; run cut idle:ask.wav speaking:next.wav; wait
bad=0; check(){ if [ "$2" = 1 ]; then echo "ok $1"; else echo "WRONG $1"; bad=$((bad+1)); fi; }
c(){ grep -c "$1" $2.log; }
check "text moves on as it reads" $([ $(c ' page ' listen) -ge 1 ] && echo 1)
check "asked over the reply: expands" $([ $(c ' view all' over) = 1 ] && echo 1)
check "asked over the reply: voice carries on" $([ $(c ' interrupted ' over) = 0 ] && grep ' voice ' over.log | grep -q 'church bell' && echo 1)
check "with the wake phrase: expands and picks up reading" $([ $(c ' view all' wake) = 1 ] && awk '/view all/{p=1} p&&/ voice /' wake.log | grep -q 'church bell' && echo 1)
check "a different request still interrupts" $([ $(c ' interrupted ' other) = 1 ] && [ $(c ' view all' other) = 0 ] && echo 1)
check "asked afterwards: expands" $([ $(c ' view all' after) = 1 ] && [ $(c ' done ' after) = 1 ] && echo 1)
check "a new request after a long reply" $([ $(c "SIM OK" again) = 1 ] && [ $(c " done " again) = 2 ] && echo 1)
check "a new request during a long reply" $([ $(c "SIM OK" cut) = 1 ] && [ $(c " done " cut) = 2 ] && echo 1)
echo "$bad wrong of 8"; echo "$T"
