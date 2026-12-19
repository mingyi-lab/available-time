# Available Time · 余时

[简体中文](README.md) · [Download for macOS](https://github.com/mingyi-lab/available-time/releases/latest) · [Report an issue](https://github.com/mingyi-lab/available-time/issues)

A menu bar battery for the hours left in your day. It counts down to bedtime while you are awake and to your next wake-up time overnight. Runs on macOS 14 or later on Apple silicon and Intel Macs. The app interface is in Simplified Chinese.

<img src="docs/status.png" alt="Menu bar battery" height="22">

If you wake up at 08:00 and go to bed at 23:00, you have 5 hours and 40 minutes left at 17:20. Click the battery to see 5.7 hours on the panel. Each square represents 30 minutes. Green shows time remaining and gray shows elapsed time.

<img src="docs/panel.png" width="348" alt="Day panel showing 5.7 hours left at 17:20">

## Install

1. Download the archive ending in `macOS-universal.zip` from the [latest release](https://github.com/mingyi-lab/available-time/releases/latest). The Source code archives contain the project files.
2. Unzip the archive, drag **余时.app** to Applications and open it. Look for the battery in the menu bar. There is no Dock icon.
3. The app is ad hoc signed and has not been notarized by Apple. If macOS cannot verify the developer, check the SHA-256 against the release notes. If you trust the download, choose **System Settings → Privacy & Security → Open Anyway**, or build from source below.

## Set your schedule

- Click the battery and then the sliders. Set wake-up (起床), bedtime (入睡) and preparation time (睡前准备提前). Click 保存 to save.
- Enable the thin progress line at the top of the screen to see progress in full screen. Adjust welcome-back and bedtime reminders independently.
- Open **•••** to preview a reminder (预览全屏提示) or quit (退出余时).

<details>
<summary>Schedule and reminder settings</summary>

<img src="docs/settings.png" width="380" alt="Wake-up and bedtime settings, progress line and reminder controls">

</details>

## Reminder behavior

Eye breaks run hourly from wake-up until bedtime. A welcome-back reminder at the same time or within the preceding 30 minutes suppresses that eye break. Other scheduled reminders are unaffected. Missed eye breaks do not accumulate while the Mac is locked, asleep or unattended.

Under an hour, the display switches to minutes. Bedtime preparation shows a countdown in seconds. Half an hour after bedtime, a pale red clock appears briefly. One hour after bedtime, it stays until wake-up, hiding while the Mac is locked or asleep.

Short reminders fade after about eight seconds. To dismiss one early, triple-click the same mouse button or tap Space three times. Both gestures use the macOS double-click interval. Holding Space or using it in a shortcut does not count. **Clicks and spaces still reach the foreground app.** Neither gesture dismisses the overnight clock.

To enable triple Space, click the menu bar battery, open Settings (设置) and choose 启用空格三连按…. Allow 余时 under System Settings → Privacy & Security → Input Monitoring and reopen the app if prompted. The app checks for the gesture only while a short reminder is visible and does not record what you type. Triple-clicking works without this permission.

## Build from source

Install Xcode Command Line Tools and Python 3, then run these commands from the repository root.

```sh
./script/test.sh
./script/build_and_run.sh --build
open dist/余时.app
```

Run `./script/test.sh --ui` in a logged-in macOS desktop session to include native battery, progress line and reminder checks.

## License

[MIT](LICENSE). The progress line draws on Timebar. See [third-party notices](THIRD_PARTY_NOTICES.md).
