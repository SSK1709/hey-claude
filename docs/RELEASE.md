Talk to Claude hands-free, on Mac and Windows.

**You need** [Claude Code](https://code.claude.com/docs) installed and signed in.

| | Download | Then |
|---|---|---|
| **Mac** (Apple silicon, macOS 26 or later) | `Effie-Mac.zip` | Unzip, move to Applications, open. macOS blocks it the first time: go to System Settings, Privacy & Security, and choose **Open Anyway**. |
| **Windows** (10 or 11, 64-bit) | `Effie-Windows-Setup.exe` | Run it. If SmartScreen appears, choose **More info**, then **Run anyway**. The first start downloads the 290 MB speech model. |

The warnings appear because these builds aren't signed with a paid certificate. They are built from this repository by GitHub Actions, and `SHA256SUMS.txt` lists their fingerprints.

## New in 1.3.0
**Mac: Past Conversations.** Choose it in the menu to read earlier conversations with the assistant, and press **Continue** to pick one back up by voice.

**Mac: old conversations are now deleted.** Effie deletes assistant conversations 7 days after you last use them. **This also applies to ones you already have, the first time you open 1.3.0, and can't be undone.** To keep any, first copy them from the folder in `~/.claude/projects` whose name ends in `HeyClaude-workspace`. Claude Code conversations in your projects aren't touched.

**Mac: fixes**
- Opening Effie twice no longer leaves two copies listening.
- Changing a setting while paused no longer makes Effie look as if it is listening.
- Building from source works in a folder that iCloud syncs.

Windows has no new features in this version.
