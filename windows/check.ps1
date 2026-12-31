# Plays scripted conversations through the app. flow: coded words. voice-check: Windows voices and the real recognizer.
param([string]$Kind = 'flow', [string]$App = "$PSScriptRoot/out/app/HeyClaude.exe")
$at = if ($Kind -eq 'flow') { 4 } else { 1 }     # the recognizer needs the processor to itself
$names = 'ask','claude','ignore','followup','bye','allow','deny','stop','mute','muteask','code'
$out = $names | ForEach-Object -ThrottleLimit $at -Parallel { [pscustomobject]@{ Name = $_; Text = (& $using:App "--$using:Kind" $_ 2>&1 | Out-String) } }
$out | ForEach-Object { "== $($_.Name)"; $_.Text }
$ok = @($out | Where-Object { $_.Text -match '(?m)^PASS ' }).Count
"$ok of $($names.Count) passed"
if ($ok -ne $names.Count) { exit 1 }
