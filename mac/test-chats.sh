#!/bin/bash
# Past conversations: the list, the 7-day cleanup (on made-up files), and picking one back up by voice (uses a little of your plan).
cd "$(dirname "$0")"; B="$PWD/build/Effie.app/Contents/MacOS/Effie"; T=$(mktemp -d); cd "$T"
bad=0; check(){ if [ "$2" = 1 ]; then echo "ok $1"; else echo "WRONG $1"; bad=$((bad+1)); fi; }
D="$T/chats"; mkdir "$D"
aged(){ date -v-$1d +%Y%m%d%H%M; }
chat(){ # id, days ago, request
  cat > "$D/$1.jsonl" <<X
{"type":"queue-operation","operation":"enqueue"}
{"type":"user","isMeta":true,"message":{"role":"user","content":"hidden"}}
{"type":"user","message":{"role":"user","content":[{"type":"text","text":"$3"}]}}
{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"One moment."}]}}
{"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","name":"Bash","input":{}}]}}
{"type":"user","message":{"role":"user","content":[{"type":"tool_result","content":"secret output"}]}}
{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"Done."}]}}
{"type":"user","message":{"role":"user","content":[{"type":"text","text":"[Request interrupted by user]"}]}}
{"type":"assis
X
  mkdir -p "$D/$1/tool-results"; touch "$D/$1/tool-results/x.txt"; touch -t "$(aged $2)" "$D/$1.jsonl" "$D/$1"; }
new=$(uuidgen); six=$(uuidgen); old=$(uuidgen); open=$(uuidgen); lone=$(uuidgen)
chat $new 0 "New one"; chat $six 6 "Six days"; chat $old 8 "Eight days"; chat $open 9 "Still open"
mkdir "$D/$lone" "$D/memory"; touch "$D/notes.jsonl"; touch -t "$(aged 9)" "$D/$lone" "$D/memory" "$D/notes.jsonl"
"$B" --chats "$D" $open > list; cat list
check "deletes only the unused 8-day-old chat" $([ "$(head -1 list)" = "deleted 1" ] && [ ! -e "$D/$old.jsonl" ] && [ ! -e "$D/$old" ] && echo 1)
check "keeps newer chats and the open one, with their folders" $(for i in $new $six $open; do [ -e "$D/$i.jsonl" ] && [ -e "$D/$i/tool-results/x.txt" ] || exit; done; echo 1)
check "clears a leftover folder" $([ ! -e "$D/$lone" ] && echo 1)
check "leaves anything that isn't a chat" $([ -d "$D/memory" ] && [ -e "$D/notes.jsonl" ] && echo 1)
check "newest first" $([ "$(grep -v '^  \|^deleted' list | cut -c10- | paste -sd, -)" = "New one,Six days,Still open" ] && echo 1)
check "shows only what was said" $([ "$(sed -n 3,4p list)" = $'   you: New one\n   effie: One moment.//Done.' ] && ! grep -q "secret\|hidden\|interrupted" list && echo 1)
saved(){ echo "$HOME/.claude/projects/$(echo "$HOME/Library/Application Support/HeyClaude/$1" | sed 's/[^A-Za-z0-9]/-/g')"; }
before=$(ls "$(saved workspace)" 2>/dev/null)
mk(){ say -v "$2" -o $1.wav --file-format=WAVE --data-format=LEF32@16000 "$3"; }
mk word Samantha "Hey Claude, remember the code word pineapple. Just say okay."; mk ask Daniel "What was the code word?"
"$B" --sim idle:word.wav > 1.log 2>&1
"$B" --sim resume=pineapple capturing:ask.wav > 2.log 2>&1
grep -hE "^[0-9.]+ (resume|send|done|phase) |SIM|no such" 1.log 2.log | cut -c1-200
"$B" --chats "$(saved test-workspace)" > after; grep -A4 -i "pineapple" after | head -6
check "picks a chat back up, in the same chat" $(grep -i -A3 "you:.*pineapple" after | grep -i -A1 "you:.*was the code" | grep -qi "effie:.*pineapple" && echo 1)
check "tests leave no trace in the real list" $([ "$before" = "$(ls "$(saved workspace)" 2>/dev/null)" ] && echo 1)
echo "$bad wrong of 8"; echo "$T"
