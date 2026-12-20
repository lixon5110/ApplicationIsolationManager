# Skydive Guard for WeChat

**[Download Auto Quit](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-AutoQuit-arm64.dmg)**　·　**[Download Sandboxed](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-arm64.dmg)**　·　[简体中文](README.md)　·　[All releases](https://github.com/lixon5110/ApplicationIsolationManager/releases)

macOS 26 · Apple Silicon · 0.3.0 · English / 简体中文

Get a local reminder when WeChat and Skydive run together. The optional Auto Quit edition can ask a selected standalone Skydive app to quit. Build a Computer Use deny rule for WeChat and compare it with the `config.toml` you select. The manager lives in the menu bar and stays out of the Dock, even with its settings window open.

This independent utility is unaffiliated with OpenAI and Tencent.

> [!IMPORTANT]
> **This utility cannot prevent Skydive from seeing WeChat, reading its accessibility elements or sending input. It cannot hide one app from another.** A Computer Use rule depends on the client that implements it. Stop control and screen sharing before opening private chats. In Skydive, press Esc twice within one second to stop the current action. Check separately that voice and sharing have ended.

## Download and install

**Choose Auto Quit to request a normal quit when both apps run together.** For reminders and file checks, choose the sandboxed edition. Both default to reminders. Install just one edition.

| Choose this for | Direct download | Contents |
|---|---|---|
| **Auto Quit** | [DMG installer](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-AutoQuit-arm64.dmg) · [ZIP](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-AutoQuit-arm64.zip) | Opt in under General. This edition runs outside App Sandbox as your user |
| **Sandboxed edition** | [SkydiveWeChatGuard-arm64.dmg](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-arm64.dmg) | Menu bar app and an Applications shortcut |
| Sandboxed ZIP | [SkydiveWeChatGuard-arm64.zip](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-arm64.zip) | Sandboxed `SkydiveWeChatGuard.app` |
| Testing client behavior | [SkydiveWeChatGuard-TestKit-arm64.zip](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-TestKit-arm64.zip) | Manager, two test apps, bilingual guides, examples and verification script |
| Building locally | [SkydiveWeChatGuard-Source.zip](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-Source.zip) | Source, tests and build scripts |
| Checking file integrity | [SHA256SUMS.txt](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SHA256SUMS.txt) | SHA-256 hashes for the six downloads above |

1. Open **About This Mac**. Check for an Apple chip and macOS 26. These builds do not run on Intel Macs.
2. Open the DMG, drag `SkydiveWeChatGuard-AutoQuit.app` or `SkydiveWeChatGuard.app` into **Applications**, then eject the disk image. For the ZIP, extract it and move the app to Applications.
3. Launch from Applications. Look at the top right of your screen. If the menu bar is crowded, open the app again in Finder to bring up its window. Closing the window keeps monitoring active. Right-click the menu bar icon to quit.
4. The app follows macOS language settings. To override the language, go to **System Settings → General → Language & Region → Applications**, choose English or Simplified Chinese, and relaunch.

**Signing**　The packages use ad hoc signatures and have no Apple Developer ID signature or notarization. Gatekeeper may block a downloaded copy. If it does, review the source and follow the local build steps below. Keep Gatekeeper, SIP and startup security enabled.

**Trouble downloading?** Open the [latest release](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest), expand **Assets** and select the precise filename. GitHub’s automatic `Source code` archives contain no compiled app. If the page returns 404, check that the repository is public or sign in with an account that has access.

<details>
<summary>Optional file integrity check</summary>

Run this in Terminal. Compare all 64 hexadecimal characters with the line for the same filename in `SHA256SUMS.txt` from the [same release](https://github.com/lixon5110/ApplicationIsolationManager/releases/tag/v0.3.0). Substitute the ZIP filename if needed. If the hash differs, stop and download the file again. The checksum checks file integrity only.

```sh
shasum -a 256 ~/Downloads/SkydiveWeChatGuard-arm64.dmg
```

</details>

## When WeChat and Skydive run together

Click the menu bar icon → **On overlap** or open **General → WeChat and Skydive**. Use **Preview Reminder** to try the alert without opening either app.

| Mode | Behavior |
|---|---|
| Monitor only | Update status. Sound has a separate switch |
| **Show reminder** (default) | Show one nonactivating panel per overlap in either launch order. **Copy Instruction** copies the text for you to send. No message is sent automatically |
| **Auto-quit Skydive** | Auto Quit edition only. A normal quit may interrupt a task. A failed request, unclear identity or a still-visible instance after five seconds brings up the reminder |

![Desktop reminder in English using simulated app data](Docs/Images/reminder-en.png)

### Enable Auto Quit

1. Disable the previous copy’s login item and quit it. Install the build with `AutoQuit` in its filename. Each edition has its own preferences and login item. Rule backup can move the app list between editions.
2. Check WeChat’s bundle ID in **Apps** and keep an exact **Deny** rule. In **General → On overlap**, choose **Auto-quit Skydive**.
3. Pick the trusted standalone `Skydive.app` or `SkydiveHelper.app`. Verify the publisher, bundle ID and Team ID before confirming. If both apps are already open, the request can be sent immediately.
4. Switching to **Show reminder** or **Monitor only** removes the binding and stops new requests. A request already sent cannot be withdrawn. Quitting WeChat never restarts Skydive.

**If you see “Check quit status”, stop control manually and confirm sharing has ended.** Dismissing the alert leaves this status visible. Click **On overlap** in the menu bar panel to see the reason.

A Codex or ChatGPT host alone will not trigger this action. The utility never closes WeChat or the host and never force-quits a process. Stop control manually if Skydive is integrated into a host, lacks an independently signed application, is invisible to macOS workspace monitoring, or has several matching instances. A 30-second limit prevents repeated quit requests during a rapid relaunch. The first frame or first input could precede a launch notification.

## Set up WeChat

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

## Everyday controls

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

## Test without real chats

Use the **test kit** in a disposable, non-sensitive session. Open `AIM Target.app` and `AIM Control.app`. These optional apps have their own Dock icons. The [test configuration](Examples/canaries.toml) denies unlisted apps, so keep it separate from your everyday setup.

1. First establish that both windows work without a deny rule. Then apply the test configuration to a compatible client and restart it.
2. Try the allowed Control window first, then the denied Target. In separate tasks, check the visible PIXEL value, the accessibility-only AX value, one click on **Test click** and typing `AIM-TEST` into the test field. Never enter real data. The field has no send action.
3. Stop the session before revealing the AX value. Reset the markers between runs. A correct token, changed counter or text in the denied window demonstrates a failure on that path. If the allowed control fails, the comparison is inconclusive. A silent response cannot prove that no data was collected.

## Data handling and removal

- The standard build uses App Sandbox with read/write access to user-selected files. [Apple’s normal quit API](https://developer.apple.com/documentation/appkit/nsrunningapplication/terminate()) prevents sandboxed apps from quitting other apps. Auto Quit runs outside App Sandbox with no privileged helper. Neither edition requires administrator rights, Accessibility, Screen Recording, Input Monitoring, Microphone or Full Disk Access.
- Neither edition uploads data. The optional binding stores the bundle ID, executable name and signing Team ID in local preferences only. Backups and event logs exclude the binding.
- The check reads the selected file once and listens for change notifications for up to 10 minutes. It never rewrites or automatically rereads the file, and keeps no saved path. Local preferences persist. The 100-entry event log contains timestamps and event types and clears on quit.
- A backup includes bundle IDs, roles and strict mode. It excludes the selected file, events, login and sound preferences. Keep exports private and remove them separately.
- To upgrade, quit the old copy and replace it in Applications. To uninstall, disable Open at login, quit and remove the app. To revert manually merged rules, restore your own configuration backup and restart the client.

## Build from source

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

[OpenAI Computer Use](https://learn.chatgpt.com/docs/computer-use) · [Skydive](https://learn.chatgpt.com/docs/features/skydive) · [Test results](Docs/Results.md) · [Technical analysis in Chinese](Docs/Feasibility.md) · [Validation matrix in Chinese](Docs/Validation.md)
