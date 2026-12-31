<div align="center">

# Effie

**Hands-free voice for Claude Code, on Mac and Windows. Say what you want done, and it gets done.**

[![Build](https://github.com/SSK1709/effie/actions/workflows/build.yml/badge.svg)](https://github.com/SSK1709/effie/actions/workflows/build.yml)
[![Download](https://img.shields.io/github/v/release/SSK1709/effie?label=download)](https://github.com/SSK1709/effie/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

<img src="docs/demo.gif" width="560" alt="A small orange character drops from the top of the screen above a glass bubble of flowing color. It listens to a request, works on it, reads out the answer, lists projects, and asks for approval.">

**[Download for Mac](https://github.com/SSK1709/effie/releases/latest/download/Effie-Mac.zip)** · **[Download for Windows](https://github.com/SSK1709/effie/releases/latest/download/Effie-Windows-Setup.exe)**

</div>

Effie sits quietly in your menu bar or system tray. Say "Hey Claude, find the biggest files in my Downloads folder" and a small bubble appears, does the work on your computer, and tells you the result. You never open a chat window.

Effie is the app's name; the words that wake it are "Hey Claude", "Claude" and "Yo". It runs on [Claude Code](https://code.claude.com/docs), using the login you already have. There is no extra account and no API key.

## What it does

- **Carries out tasks**, not just answers: files, apps, web research, writing, and anything Claude Code is connected to.
- **Starts fast.** Your request goes to Claude at the first short pause, and the reply is read aloud while it is still being written.
- **Keeps the conversation going.** After a reply, just keep talking. Say "that's it, thanks" to finish.
- **Asks before risky actions.** You see exactly what would run and answer yes or no, by voice or click.
- **Can use your screen (Mac, optional).** When a task can't be scripted, Claude can look at the screen, click and type for you.
- **Codes by voice.** Say "Claude Code mode", pick a project, and describe the change.
- **Listens privately.** Your speech is turned into text on your own computer.
- **Goes quiet on request.** "Claude, mute" silences it until "Claude, unmute".

## Install

First, install [Claude Code](https://code.claude.com/docs) and sign in once. Then:

### Mac
Needs Apple silicon and macOS 26 or later.

1. Download [Effie-Mac.zip](https://github.com/SSK1709/effie/releases/latest/download/Effie-Mac.zip), unzip it, and move **Effie** to Applications.
2. Open it. macOS will block it, because this free build isn't notarized by Apple. Go to **System Settings > Privacy & Security**, scroll down, and choose **Open Anyway**.
3. Allow the microphone, then say "Hey Claude".

After an update, macOS may ask for permissions again. Building it yourself avoids the warning: `cd mac && ./build.sh install` (needs Apple's command line tools: `xcode-select --install`).

### Windows
Needs 64-bit Windows 10 (version 2004 or later) or Windows 11.

1. Download and run [Effie-Windows-Setup.exe](https://github.com/SSK1709/effie/releases/latest/download/Effie-Windows-Setup.exe). If SmartScreen appears, choose **More info**, then **Run anyway**. The installer isn't signed with a paid certificate.
2. The first start downloads the speech recognizer (290 MB, once).
3. Say "Hey Claude". The icon is in the system tray, perhaps behind the **^** arrow.

<img src="docs/windows.png" width="640" alt="Effie on Windows: reading out an answer, and asking for approval before moving files to the Recycle Bin.">

A [portable zip](https://github.com/SSK1709/effie/releases/latest/download/Effie-Windows-Portable.zip) is available too. The Windows version is new: it is tested automatically on GitHub's Windows machines but has had little use on real PCs, so [reports are very welcome](https://github.com/SSK1709/effie/issues/new/choose).

## What to say

| To | Say |
|---|---|
| Start | "Hey Claude…", "Claude…", "Yo…", or press **Ctrl+Option+Space** (Mac) / **Ctrl+Alt+Space** (Windows) |
| Stop it | "Stop", "never mind", "cancel" (while it is talking on Windows: "Hey Claude, stop") |
| Finish | "That's it, thanks", "I'm good", "bye" |
| Approve or refuse | "Yes", "go ahead" / "No" |
| See the whole reply | "Show the full reply", or click the small arrow |
| Silence it | "Claude, mute" / "Claude, unmute" |
| Code | "Claude Code mode", "switch to *project*", "start a new project called *name*" |
| Go back | "Exit code mode" |

Some things to try:

- "Hey Claude, what's taking up space on this computer?"
- "Hey Claude, rename the screenshots on my desktop by what's in them."
- "Hey Claude, compare these three flights and put it in a document."
- "Claude Code mode." "The sign-up button does nothing on phones. Find out why and fix it."

## Settings

Click the menu bar or tray icon to change the wake words, model (Opus, Sonnet or Haiku), voice, permissions, whether it keeps listening after a reply, and whether it opens at login. On a Mac you can also choose between two looks, Lava Rivers and Swirls. To use a Siri voice there, select it in System Settings as the system voice.

### Letting it use your screen (Mac)
This is off until you choose **Use the Screen When Needed** in the menu and allow **Screen Recording** and **Accessibility** when macOS asks. Reopen Effie afterwards. Claude still prefers files, commands and scripts, and turns to the screen only when those can't do the job.

- While it works, pictures of the whole display go to Claude, including anything private that is visible. Effie doesn't save them. Known password managers and Effie's own bubble are left out.
- It asks before a click or key press that appears to send, publish, buy, delete, install or agree to something, and before anything in System Settings or a terminal. It recognizes these by the words on the button, so keep an eye on it in apps with unlabeled buttons.
- It doesn't type into password fields it can recognize, or touch macOS permission windows or known password managers.
- It waits while you use the mouse or keyboard. Say "stop" to end it.

## Mac and Windows compared

| | Mac | Windows |
|---|---|---|
| Speech recognition, on your computer | Built into macOS | [Moonshine](https://github.com/moonshine-ai/moonshine), English |
| Voice | Siri and other system voices | Windows voices |
| Interrupt a reply by just talking | Yes | With headphones, as an option |
| Code mode, approvals, mute, projects | Yes | Yes |
| Past conversations: read, continue, delete after 7 days | Yes | Not yet |
| Take a photo when asked | Yes | Not yet |
| See the screen, click and type | Yes, optional | Not yet |

## Privacy and safety

- **Sound stays on your computer.** It is transcribed there and never saved. While idle, only the last few seconds are kept in memory. **Pause Listening** turns the microphone off completely.
- **The text of your requests goes to Claude** through Claude Code, like anything you type there. Whatever Claude needs to read for a task goes with it.
- **Conversations are saved as text on your computer**, in Claude Code's own history. On a Mac, **Past Conversations** in the menu lets you read them and pick one back up, and Effie deletes assistant conversations 7 days after you last use them. Conversations in your projects are left to Claude Code.
- **It can act on your computer.** By default Claude Code's automatic mode decides what is safe and asks about the rest. Choose **Ask before every change** in the menu to be asked more often.
- **Anyone within earshot can talk to it**, including a video that says "Hey Claude". Mute or pause it when that matters.
- It collects no statistics and has no server.
- It uses your Claude plan's normal limits.

## Troubleshooting

| Problem | Try |
|---|---|
| It doesn't hear you | Check the microphone permission: **System Settings > Privacy & Security** on a Mac, **Settings > Privacy & security > Microphone** (allow desktop apps) on Windows. |
| "I can't find Claude Code" | Run `claude` in a terminal and sign in, then reopen Effie. |
| It wakes up by accident | Turn off "Claude" or "Yo" on its own under **Wake Words**. |
| It misses "Yo" | Follow it straight away with your request, or use "Hey Claude". |
| It cuts you off | Finish the sentence without a long pause. A sentence ending in "and" or "to" gets extra time. |

## How it works

```mermaid
flowchart LR
  mic[Microphone] --> hear[Speech to text<br>on your computer]
  hear --> flow{Wake word?<br>Command?<br>Finished?}
  flow -->|request| cc[Claude Code<br>one running session]
  cc -->|asks first| ok[Your yes or no]
  ok --> cc
  cc -->|words as they are written| say[Voice and bubble]
  say --> flow
```

One Claude Code session stays open, so there is no start-up wait between requests. The text is re-read several times a second while you speak, which is how it reacts to a wake word in the middle of a sentence.

- [Inside the Mac app](docs/MAC.md) (Swift, no third-party code)
- [Inside the Windows app](docs/WINDOWS.md) (C#)
- [Contributing](CONTRIBUTING.md)

## License

[MIT](LICENSE). The Windows version uses [other open-source software](windows/THIRD-PARTY.txt).

This is an unofficial community project, not made or endorsed by Anthropic. "Claude" and "Claude Code" are Anthropic's names.
