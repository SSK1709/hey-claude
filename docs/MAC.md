# Inside the Mac app

Swift, no third-party code. Paths here are inside [`mac/`](../mac).

- `./build.sh install` rebuilds and copies the app to ~/Applications.
- `./test.sh` plays synthetic speech through the app and real Claude (uses a little of your plan).
- `Sources/Phrases.swift`: wake phrase, yes/no and stop words.
- `Sources/Assistant.swift`: conversation flow and pause lengths.
- `Sources/ClaudeSession.swift`: how Claude is run, and its instructions.
- `Sources/Listener.swift`: microphone and on-device transcription.
- `Sources/Projects.swift`: Claude Code mode: project list, name matching and mode phrases.
- `./test-code.sh` tests Claude Code mode in throwaway folders.

## Look and feel
- `Sources/Clawd.swift`: the character. Each mood (idle, listening, working, speaking, asking, sad) is a pose in `Pose.of`.
- `Sources/Liquid.swift`: the Iris Ember colors, the merging-bubble shape and the mode slider.
- `Sources/Overlay.swift`: the glass window.
- Preview without a microphone or Claude: `"build/Effie.app/Contents/MacOS/Effie" --ui idle,listen,heard,work,reply,choose,code,mini,approve,fail --backdrop=dark` (or `light`, `photo`).

## New projects
Say "start a new project" (optionally "called …" and "that …"), pick **New project** in the list, or use the menu. The folder is created beside most of your existing projects (`Project.parent`). It never replaces an existing folder.

## Speed
A request goes to Claude at the first short pause (`sendEarly`). The answer is held until the usual pause has passed, and dropped if you keep talking (`dropEarly`), so nothing is said or shown early. At most two early sends are dropped per request.

## Wake words
"Hey / Hi / Hello / Yo / Okay / Good morning Claude" work anywhere in a sentence. "Claude" and "Yo" alone work only as the first word of a remark, and can be turned off in the menu under Wake Words. `./test-wake.sh` checks wake-ups and near-misses.

## Talking over a reply
During a conversation the microphone uses macOS echo cancelling (`Listener.setEcho`), so Claude's own voice is removed from what it hears. `Phrases.interrupts` decides whether words spoken over a reply stop it. `./test-talk.sh` checks this silently; `--live "question"` checks it with the real microphone and speakers.

## Past conversations
`Sources/Chats.swift` lists the chats Claude Code saved for the assistant's own folder, shows them, and deletes those unused for `Chat.days`, except the one in use. Projects' chats are never touched. Tests use a separate folder (`test-workspace`), so they don't show up in the list. `./test-chats.sh` checks this.

## One copy at a time
The real app holds a lock (`OnlyCopy` in `main.swift`), so a second copy quits. So does a copy started with an option it doesn't know. Test modes don't take the lock.

## Mute mode
"Mute mode" or "Claude, mute" silences the app until "Claude, unmute" (`Phrases.mutes` / `unmutes`); the shortcut and menu work too. Work already under way continues and is reported on unmuting. `./test-mute.sh` checks it.

## Signing off
`Phrases.goodbye` recognizes remarks made up entirely of sign-off words ("okay, that's it, thanks") and closes the bubble at once. `./test-bye.sh` checks what should and shouldn't count.

## If it ever freezes
The audio engine must never wait for the main thread or the other way round (see the note in `Listener.swift`). Check with `open -n --stdout /tmp/stress.txt "build/Effie.app" --args --mic-stress`, which switches the microphone for 45 seconds and prints OK or FROZEN.

## Camera
"Take a photo" makes Claude run the app's own `--photo` command (`Sources/Photo.swift`), which turns the camera on for about two seconds. Set `EFFIE_FAKE_PHOTO=/some/picture.jpg` to test without the camera.

## Using the screen
`Sources/Screen.swift` is a small MCP server inside the app (`--screen-server`), started by Claude Code when "Use the Screen When Needed" is on. Its tools are look, click, type, press, scroll, drag and confirm; each returns a new picture and the positions of the front window's controls.

- `allow` decides what may go ahead. Risky actions are refused until Claude repeats them through `confirm`, which a permission rule always sends to the user. `risky`, `guarded` and `forbidden` hold the words and apps.
- Clicks made by the tools carry a mark (`Screen.mark`) that Effie's own window ignores, so Claude can't press Allow for itself.
- `./test-screen.sh` checks all this on a small practice window, and `./test-screen.sh claude` does it by voice through Claude. Both move the mouse; `EFFIE_SCREEN_ONLY` keeps them to that window.

## Text on screen
A reply is split into three-line passages (`Sources/Captions.swift`) that change as the voice reaches them. The arrow, or "show me the whole thing", shows all of it (`Phrases.look`). `./test-text.sh` checks this.

## Colors
`Sources/Tide.swift` holds the thirteen palettes and the order they flow in (`seconds` sets the pace). Lightness behind text is capped so white text stays readable. `--ui page1 --palettes` steps through them.
Two looks, chosen in the menu under Colors: Lava Rivers (`Sources/Lava.swift`, the default) and Swirls (`Sources/Fluid.swift`, preview with `--swirls`).
