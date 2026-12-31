Talk to Claude hands-free, on Mac and Windows.

**You need** [Claude Code](https://code.claude.com/docs) installed and signed in.

| | Download | Then |
|---|---|---|
| **Mac** (Apple silicon, macOS 26 or later) | `Effie-Mac.zip` | Unzip, move to Applications, open. macOS blocks it the first time: go to System Settings, Privacy & Security, and choose **Open Anyway**. |
| **Windows** (10 or 11, 64-bit) | `Effie-Windows-Setup.exe` | Run it. If SmartScreen appears, choose **More info**, then **Run anyway**. The first start downloads the 290 MB speech model. |

The warnings appear because these builds aren't signed with a paid certificate. They are built from this repository by GitHub Actions, and `SHA256SUMS.txt` lists their fingerprints.

## New in 1.2.0
**Mac: Effie can use your screen (optional, new).** When a task can't be scripted, Claude can look at the screen, click and type. It is off until you choose **Use the Screen When Needed** in the menu. While it works, pictures of your whole display go to Claude. It has mostly been tested on a small practice window so far, so start with something harmless and [report problems](https://github.com/SSK1709/effie/issues/new/choose). [How it works and what it asks about](https://github.com/SSK1709/effie#letting-it-use-your-screen-mac)

Windows has no new features in this version.
