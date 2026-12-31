# Inside the Windows app

C# and WPF. Paths here are inside [`windows/`](../windows).

- `Core/` is the behavior, with nothing Windows-specific in it, so it can also be tested on a Mac. It follows the Mac files one to one: `Assistant.cs` (conversation flow), `Phrases.cs` (wake words and commands), `ClaudeSession.cs`, `Listener.cs`, `Speaker.cs`, `Project.cs`. When you change behavior in one app, change it in the other.
- `App/` is Windows: `Speech.cs` (recognizer and its download), `Audio.cs` (microphone, voices, sounds), `Look.cs` (colors, lava, character, slider), `Overlay.cs` (the window), `Program.cs` (tray menu).

## Build
With the .NET 10 SDK:

```powershell
cd windows
dotnet publish HeyClaude.csproj -c Release -o out/app
out/app/HeyClaude.exe
```

## Checks
```powershell
out/app/HeyClaude.exe --check | Out-Host          # phrases
./check.ps1 -Kind flow                            # scripted conversations, no sound needed
./check.ps1 -Kind voice-check                     # the same, spoken by Windows voices and heard by the real recognizer
out/app/HeyClaude.exe --shoot out/pictures | Out-Host   # a picture of every state
```
The conversations use a scripted stand-in for Claude (`FakeClaude` in `Core/Checks.cs`), so they cost nothing. GitHub Actions runs all of these on every push.

## Different from the Mac app
- Speech recognition is [Moonshine](https://github.com/moonshine-ai/moonshine) through [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx), because Windows has no comparable recognizer built in.
- There is no echo cancelling. While a reply is read aloud, only a full wake phrase ("Hey Claude, stop") interrupts it, unless **Interrupt by Talking** is on, which needs headphones.
- No camera command and no Swirls look yet.
