#!/bin/bash
# Tests the screen tools on a small practice window. Moves the mouse for about 20 seconds; keep your hands off meanwhile.
# The terminal you run it from needs Screen Recording and Accessibility. Only the practice window is seen or touched.
# `./test-screen.sh claude` also lets Claude use them (uses a little of your plan).
cd "$(dirname "$0")"; B="$PWD/build/Effie.app/Contents/MacOS/Effie"; T=$(mktemp -d); A="$T/EffiePractice.app"
mkdir -p "$A/Contents/MacOS"; swiftc test-screen/Practice.swift -o "$A/Contents/MacOS/EffiePractice" || exit 1
printf '<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>local.effie.practice</string><key>CFBundleName</key><string>EffiePractice</string><key>CFBundleExecutable</key><string>EffiePractice</string></dict></plist>' > "$A/Contents/Info.plist"
touch "$T/log"; open -n "$A" --args "$T/log" $([ "${1:-}" = claude ] && echo top); sleep 1.5
export EFFIE_SCREEN_ONLY=EffiePractice
trap 'pkill -f "$A/Contents/MacOS/EffiePractice"' EXIT
if [ "${1:-}" = claude ]; then
  cd "$T"; mk(){ say -v Samantha -o $1.wav --file-format=WAVE --data-format=LEF32@16000 "$2"; }
  mk go "Hey Claude, look at my screen. In the practice window, type hello there in the message field, press the green button, and then press send."
  mk yes "Yes."; "$B" --sim idle:go.wav approval:yes.wav --screen --overlay --long > sim.log 2>&1
  grep -E "^[0-9.]+ (phase|send|tool|approval|answer|done)|SIM" sim.log | cut -c1-300; echo "--- the window saw:"; cat log
  [ "$(cat log)" = $'Green|hello there\nSend|hello there' ] && echo PASS || echo "FAIL (see $T)"
else python3 test-screen/check.py "$B" "$T/log"; fi
