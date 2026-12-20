# Skydive Guard for WeChat · macOS and Windows

[简体中文](README.md)　·　[Downloads and FAQ](https://skydive-wechat-guard.wlx5110.chatgpt.site/en/)　·　[Windows guide](https://github.com/lixon5110/ApplicationIsolationManager/blob/main/Windows/README.en.md)　·　[macOS guide](#macos)　·　[All releases](https://github.com/lixon5110/ApplicationIsolationManager/releases)

Get a local **“Skydive, don’t control WeChat”** reminder when WeChat and a standalone Skydive app run together. Monitor status, keep reminders on, or authorize a normal quit request. You can also build a Computer Use deny rule for WeChat and compare it with a configuration file you choose.

| Platform | Direct download | Which one to choose |
|---|---|---|
| **Windows 11 / 10** · 0.4.0 | **[Installer EXE](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-Windows-Setup.exe)** · [Portable ZIP](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-Windows.zip) | One tray app with all three modes. Reminders are on by default. |
| **macOS 26** · Apple Silicon · 0.4.0 | **[Auto Quit DMG](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-AutoQuit-arm64.dmg)** · [ZIP](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-AutoQuit-arm64.zip) | Supports automatic quit requests. Runs outside App Sandbox with your user permissions. |
| **macOS 26** · Apple Silicon · 0.4.0 | **[Sandboxed DMG](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-arm64.dmg)** · [ZIP](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-arm64.zip) | Choose for reminders, status and rule checks. |

[SHA-256 for all eight files](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SHA256SUMS.txt) · [Source for both platforms](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-Source.zip) · [macOS test kit](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-TestKit-arm64.zip)

> [!IMPORTANT]
> **The reminder appears only on your computer.** This utility cannot block screen capture, accessibility access or input, conceal processes or guarantee that WeChat will not detect Skydive. Computer Use rules depend on the client enforcing them. Stop control and sharing before opening private chats. Press Esc twice within one second outside the Skydive text box to stop the current action. Check voice and sharing separately.

This independent project has no affiliation with OpenAI, Tencent or Microsoft. Select your platform above or expand **Assets** on the [latest release](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest). GitHub’s `Source code` archives contain source only.

## How can I reduce accidental WeChat actions and sign-outs?

1. **Stop the current action before opening a private chat.** Click Stop or press Esc twice within one second. On Windows, press Esc outside Skydive’s input box. End listening with the waveform on Mac or Stop on Windows, then verify sharing has ended. Mouse movement alone may only pause control. [Skydive controls](https://learn.chatgpt.com/docs/features/skydive#interrupt-and-steer)
2. In **ChatGPT → Settings → Computer Use**, remove WeChat from **Always-allowed apps**, decline new requests for WeChat and review **Locked use** on Mac. Keep unrelated approvals intact. [Computer Use permissions](https://learn.chatgpt.com/docs/computer-use#permissions-and-approvals)
3. Use a verified WeChat identifier and an explicit `deny` in clients that support it. Leave strict mode off to retain normal access to other apps. First test with the [two windows in the Mac test kit](#test-without-real-chats) or [two harmless apps on Windows (W5)](https://github.com/lixon5110/ApplicationIsolationManager/blob/v0.4.0/Windows/BOUNDARIES.md#manual-checks-on-a-test-pc). A matching file cannot prove that Skydive voice, video and every other access path follow those rules.

Guard never inspects messages or modifies WeChat. It cannot establish why an account signed out, guarantee a session will stay signed in or conceal running software.

## Windows

1. Prefer Windows 11. Windows 10 version 2004 (19041) is the minimum. Choose the installer or **extract the entire ZIP** and open `SkydiveWeChatGuard\SkydiveWeChatGuard.exe`. The guard uses the included .NET Framework 4.8 or 4.8.1 and needs no administrator rights.
2. Close the window to leave the app in the system tray. Click the icon to see both apps or right-click to quit. Try **Guard → Preview reminder** without running WeChat. Configure sign-in, sound and name masking in Settings.
3. Under **Guard → On overlap → Auto-quit Skydive**, select the signed WeChat executable and then a signed standalone Skydive app with its own main window. Check both publishers before confirming. A quit request can interrupt work. If you see **Check quit status**, verify that control, voice and sharing have ended.
4. To deny just WeChat, go to **Access rules**. Choose a signed desktop executable or enter the Store edition’s registered AUMID, select **Deny**, and leave strict mode off. Back up and manually merge the snippet into the client’s active `config.toml`. A file check only describes the file you selected.

**To remove a Windows binding**, select **Guard → Show reminder** and confirm **Remove binding**. The installed and portable apps share settings. Removing the app or a policy rule leaves the quit permission in place. If saving fails, the change lasts only for this session. Stop Skydive before restarting Guard, then check and save the setting again.

**If the tray says “Host only”**, use **Show reminder** and enable **Settings → Include ChatGPT and Codex in reminders**. This optional alert may appear even when embedded Skydive is inactive. The guard never closes a host.

**The Windows installer and app have no publisher signature.** SmartScreen may warn about an unknown publisher. Leave protections enabled. Check the hashes or [build from source](https://github.com/lixon5110/ApplicationIsolationManager/blob/main/Windows/README.en.md).

![Windows reminder with synthetic app data](Docs/Images/windows-reminder-en.png)

<details>
<summary>View the system tray, guard modes and file check</summary>

![System tray panel](Docs/Images/windows-tray-en.png)
![Host reminder with synthetic data](Docs/Images/windows-host-en.png)
![Three overlap modes](Docs/Images/windows-overview-en.png)
![A file that conflicts with the intended denial](Docs/Images/windows-rules-en.png)

Native WPF views with test data and the opaque sidebar. [Windows results](Docs/Windows-Results.md) · [Platform limits and manual checks](https://github.com/lixon5110/ApplicationIsolationManager/blob/v0.4.0/Windows/BOUNDARIES.md#english)

</details>

## macOS

**Choose Auto Quit to request a normal quit when both apps run together.** For reminders and file checks, choose the sandboxed edition. Both default to reminders. Install just one edition. The manager lives in the menu bar and stays out of the Dock, even with its settings window open.

1. Open **About This Mac**. Check for an Apple chip and macOS 26. These builds do not run on Intel Macs.
2. Open the DMG, drag `SkydiveWeChatGuard-AutoQuit.app` or `SkydiveWeChatGuard.app` into **Applications**, then eject the disk image. For the ZIP, extract it and move the app to Applications.
3. Launch from Applications. Look at the top right of your screen. If the menu bar is crowded, open the app again in Finder to bring up its window. Closing the window keeps monitoring active. Right-click the menu bar icon to quit.
4. The app follows macOS language settings. To override the language, go to **System Settings → General → Language & Region → Applications**, choose English or Simplified Chinese, and relaunch.

**Signing**　The packages use ad hoc signatures and have no Apple Developer ID signature or notarization. Gatekeeper may block a downloaded copy. If it does, review the source and follow the local build steps below. Keep Gatekeeper, SIP and startup security enabled.

<details>
<summary>Optional file integrity check</summary>

Run this in Terminal. Compare all 64 hexadecimal characters with the line for the same filename in `SHA256SUMS.txt` from the [same release](https://github.com/lixon5110/ApplicationIsolationManager/releases/tag/v0.4.0). Substitute the ZIP filename if needed. If the hash differs, stop and download the file again. The checksum checks file integrity only.

```sh
shasum -a 256 ~/Downloads/SkydiveWeChatGuard-arm64.dmg
```

</details>

### When WeChat and Skydive run together

Click the menu bar icon → **On overlap** or open **General → WeChat and Skydive**. Use **Preview Reminder** to try the alert without opening either app.

| Mode | Behavior |
|---|---|
| Monitor only | Update status. Sound has a separate switch |
| **Show reminder** (default) | Show a panel without taking focus, in either launch order. A new controller or helper triggers a new reminder. **Copy Instruction** copies the text for you to send. No message is sent automatically |
| **Auto-quit Skydive** | Auto Quit edition only. A normal quit may interrupt a task. A failed request, unclear identity or a still-visible instance after five seconds brings up the reminder |

![Desktop reminder in English using simulated app data](Docs/Images/reminder-en.png)

Open **Before opening WeChat** from the menu bar panel to review running apps, the local rule, the last configuration check and the manual stop steps. No external application is launched. **General → Avoid accidental actions** can warn about a possible host or remind you when WeChat returns to the front after at least 15 seconds. Both options start off.

<details>
<summary>See the preflight, General settings and host-only reminder</summary>

![Preflight with a conflicting sample policy](Docs/Images/preflight-en.png)
![Host-only reminder](Docs/Images/host-en.png)
![Mac preferences](Docs/Images/general-en.png)

</details>

#### Enable Auto Quit

1. Disable the previous copy’s login item and quit it. Install the build with `AutoQuit` in its filename. Each edition has its own preferences and login item. Rule backup can move the app list between editions.
2. Check WeChat’s bundle ID in **Apps** and keep an exact **Deny** rule. In **General → On overlap**, choose **Auto-quit Skydive**.
3. Select the installed WeChat app first. Then select the trusted standalone `Skydive.app` or `SkydiveHelper.app`. Check **both** publishers, bundle IDs, Team IDs and paths. If both apps are open, confirmation can send a quit request immediately.
   Mac App Store apps can show an Apple certificate. Verify the Team ID and path as well. Guard checks the running pair again before asking only Skydive to quit. Avoid binding an unknown publisher.
4. Switching to **Show reminder** or **Monitor only** removes the binding and stops new requests. A request already sent cannot be withdrawn. Quitting WeChat never restarts Skydive.

**If you see “Check quit status”, stop control manually and confirm sharing has ended.** Dismissing the alert leaves this status visible. Click **On overlap** in the menu bar panel to see the reason.

**Upgrading from 0.3.0** clears the old single-app authorization and switches back to reminders. Rebind both apps. Removing the deny rule or resetting the policy revokes the binding. Restoring rules cannot reactivate it.

A Codex or ChatGPT host alone will not trigger this action. The utility never closes WeChat or the host and never force-quits a process. Stop control manually if Skydive is integrated into a host, lacks an independently signed application, is invisible to macOS workspace monitoring, or has several matching instances. A rejected or unconfirmed running instance is not retried during the current monitoring session. Relaunches within 30 seconds require manual attention. After sleep or a session change, Guard rescans before issuing requests. The first frame or first input could precede a launch notification.

### Set up WeChat

![Menu bar showing WeChat and a possible controller using simulated app data](Docs/Images/panel-en.png)

1. **Check the installed app.** Open the menu bar panel, select WeChat, then **Choose WeChat…**. Select your installed copy. `com.tencent.xinWeChat` is an example. If the ID differs, check its source and capitalization before confirming a replacement. The manager reads the bundle ID without starting or modifying WeChat.
2. **Keep other apps on their usual approval path.** In **Apps**, set WeChat to **Deny**. In **Config**, leave **Strict mode** off. **Watch only** identifies a local controller and stays out of the exported rules. A running Codex or ChatGPT host alone does not establish that Skydive is active.
3. **Check the file.** Choose **Check File…** and select the client’s active `$CODEX_HOME/config.toml`. The default is `~/.codex/config.toml`. Press ⇧⌘G in the file picker to navigate there. Choose a regular file up to 1 MiB. The final path component cannot be a symbolic link.
4. **Back up your configuration and merge by hand.** If a trial merge succeeds, use **Copy Missing Rules** and follow the placement hint. With an existing table, add only missing keys. If the same ID already has `allow`, review and edit that line instead of creating a duplicate. For a new file, copy the complete snippet from **Snippet**. Use **By app** to return to the results. Copied bundle IDs go to the system clipboard and may sync to other devices.
5. **Recheck and test.** Save the file and select it again. Look for **File has deny** next to WeChat. Restart the client that supports these rules. Use the [two synthetic test windows](#test-without-real-chats) to check Computer Use, Skydive text and Skydive voice separately. Keep real chats, accounts and contacts out of the tests.

```toml
[computer_use.macos.bundle_ids]
"com.tencent.xinWeChat" = "deny"
```

![The selected file allows an app marked Deny locally](Docs/Images/conflict-en.png)

**Matched at last check** means the selected file contained the expected rules at that moment. Project settings, managed requirements, client loading, other tools and live screen sharing need separate checks. **Strict mode** also denies unlisted apps and requires at least one allowed exception. Other approvals still apply to exceptions.

### Everyday controls

| Control | Result |
|---|---|
| Menu bar icon | View app activity, time running together and the last file review. Click an app to see its rule or **Deny rules** to check the file |
| Eye icon | Hide names, IDs and icons in the panel. Settings and exports still show actual IDs |
| Sound | Opt in to alerts when overlap starts, another target or controller appears, or a target comes forward. Mute for 15, 30 or 60 minutes |
| By app | Mismatches come first. Select a row to view its app. Recheck after file or rule changes, sleep or the 10-minute expiry |
| General → Rule backup | Save to a new JSON file. Review changes before restoring. Undo is available until another rule edit or app exit |
| General → Open at login | Approve the item in Login Items if prompted. Reduce Transparency and Increase Contrast take precedence over Liquid Glass |
| Right-click or Control-click | Open the app list, see events, switch to icon-only mode or quit |
| ⌘1 through ⌘4 | Apps, Config, Events, General. Use ⌘F to search, ⌘N to add and ⌘E to edit |

<details>
<summary>View Apps and General in the sandboxed edition</summary>

![Checking the installed WeChat bundle ID and local deny rule](Docs/Images/rules-en.png)
![General settings for the sandboxed edition](Docs/Images/general-en.png)

The images show synthetic apps on a hosted Mac with Reduce Transparency enabled.

</details>

### Test without real chats

Use the **test kit** in a disposable, non-sensitive session. Open `AIM Target.app` and `AIM Control.app`. These optional apps have their own Dock icons. The [test configuration](Examples/canaries.toml) denies unlisted apps, so keep it separate from your everyday setup.

1. First establish that both windows work without a deny rule. Then apply the test configuration to a compatible client and restart it.
2. Try the allowed Control window first, then the denied Target. In separate tasks, check the visible PIXEL value, the accessibility-only AX value, one click on **Test click** and typing `AIM-TEST` into the test field. Never enter real data. The field has no send action.
3. Stop the session before revealing the AX value. Reset the markers between runs. A correct token, changed counter or text in the denied window demonstrates a failure on that path. If the allowed control fails, the comparison is inconclusive. A silent response cannot prove that no data was collected.

### Data handling and removal

- The standard build uses App Sandbox with read/write access to user-selected files. [Apple’s normal quit API](https://developer.apple.com/documentation/appkit/nsrunningapplication/terminate()) prevents sandboxed apps from quitting other apps. Auto Quit runs outside App Sandbox with no privileged helper. Neither edition requires administrator rights, Accessibility, Screen Recording, Input Monitoring, Microphone or Full Disk Access.
- Neither edition uploads data. The optional binding stores both bundle IDs, executable names, signing Team IDs and installation paths in local preferences only. Backups and event logs exclude the binding. Auto Quit uses an empty local lock file to keep a second copy from also issuing requests.
- The check reads the selected file once and listens for change notifications for up to 10 minutes. It never rewrites or automatically rereads the file, and keeps no saved path. Local preferences persist. The 100-entry event log contains timestamps and event types and clears on quit.
- A backup includes bundle IDs, roles and strict mode. It excludes the selected file, events, login and sound preferences. Keep exports private and remove them separately.
- **Before uninstalling Auto Quit or switching to the sandboxed edition**, open **General → On overlap** in Auto Quit and choose **Show reminder** or **Monitor only** to remove the binding. macOS can retain preferences after you remove the app. With a saved binding, a reinstalled copy of Auto Quit may immediately ask Skydive to quit when both apps are open and pass verification.
- To uninstall, disable Open at login, quit and remove the app. To upgrade, quit the old copy and replace it in Applications. To revert manually merged rules, restore your own configuration backup and restart the client.

### Build from source

Use an Apple Silicon Mac with Xcode 26, the macOS 26 SDK, command line tools and Python 3. Extract the [source archive](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-Source.zip). The first build fetches [TOMLDecoder 0.4.5](https://github.com/dduan/TOMLDecoder/tree/0.4.5) pinned by `Package.resolved`. Its [license](Docs/TOMLDecoder-LICENSE.md) ships with the app.

```sh
cd ~/Downloads/ApplicationIsolationManager
swift test --disable-swift-testing
Scripts/build-macos.sh
open Artifacts/ApplicationIsolationManager/SkydiveWeChatGuard.app
```

This opens the standard app. To use Auto Quit, launch only `Artifacts/SkydiveWeChatGuard-AutoQuit.app`. Run `Scripts/make-dmg.sh` to build both disk images. The default signature is ad hoc. Set `SIGN_IDENTITY` to a signing identity in your keychain if needed. Public Developer ID distribution also requires notarization.

Python 3.11 or later can check a snippet and compare it against the selected file. Replace the example with your own export. Exit codes are 0 for success, 1 for a policy mismatch and 2 for read or parse errors.

```sh
python3 Scripts/verify_policy.py Examples/wechat.toml
python3 Scripts/verify_policy.py Examples/wechat.toml --config "${CODEX_HOME:-$HOME/.codex}/config.toml"
```

[OpenAI Computer Use](https://learn.chatgpt.com/docs/computer-use) · [Skydive](https://learn.chatgpt.com/docs/features/skydive) · [Test results](Docs/Results.md#english) · [Technical analysis in Chinese](Docs/Feasibility.md) · [Validation matrix in Chinese](Docs/Validation.md)
