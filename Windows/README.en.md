# Skydive Guard for WeChat · Windows

**[Download the installer](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-Windows-Setup.exe)** · [Portable ZIP](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-Windows.zip) · [Checksums](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SHA256SUMS.txt) · [简体中文](README.md) · [All releases](https://github.com/lixon5110/ApplicationIsolationManager/releases)

0.4.0 · Windows 10 version 2004 (19041) or later, or Windows 11 · English and Simplified Chinese

When WeChat and a standalone Skydive process run together, a reminder appears once in the corner of your screen. **“Skydive, don’t control WeChat.”** You can copy the instruction or bind both apps to request a normal quit. All three modes are available in one Windows app.

> [!IMPORTANT]
> The reminder is local. The guard cannot block screen capture, UI Automation or input, conceal processes or guarantee compatibility. Stop control, voice and screen sharing before opening private chats. Press Esc twice within one second **outside the Skydive text box** to stop the current action. Check voice and screen sharing separately.

## Install and start

1. Prefer a Windows 11 release that still receives security updates. This WPF app uses the included .NET Framework 4.8 or 4.8.1. Normal use requires no admin rights, Python, Visual Studio or .NET SDK.
2. **Installer** — Run `SkydiveWeChatGuard-Windows-Setup.exe`, select a language and follow the wizard. It installs for the current user in `%LOCALAPPDATA%\Programs\SkydiveWeChatGuard` by default. Open “Skydive Guard for WeChat” or “Skydive 微信守护” from Start.
3. **Portable ZIP** — Alternatively, extract the entire `SkydiveWeChatGuard-Windows.zip` to a permanent local folder. Open `SkydiveWeChatGuard\SkydiveWeChatGuard.exe`. Keep the EXE, configuration and both DLLs together.
4. Close the main window to leave the guard in the system tray. Click the icon to see status. Right-click for settings, mute and quit. If the icon is hidden, expand the tray or launch the app again to reopen the same window.
5. Under **Settings**, choose a language and configure sign-in, sound and name masking. **Open at sign-in** starts in the tray. Ctrl+1 to Ctrl+4 switch pages. Esc hides the main window.

**The installed and portable editions share your Windows user settings.** Uninstalling the guard or deleting the portable folder leaves existing bindings in place. After you reinstall or switch editions, the guard may immediately request that Skydive quit if both bound apps are running and pass verification. To revoke this permission before removing or switching editions, select **Guard → Show reminder** and confirm **Remove binding**. Deleting a policy rule leaves this permission in place.

**If saving fails, the change lasts only for this session.** The old permission can return on the next launch. Stop Skydive and check file permissions before restarting Guard, then check and save the setting again.

**If the tray says “Host only”**, select **Show reminder**, then turn on **Settings → Include ChatGPT and Codex in reminders**. With WeChat and either host running, look for “Check Skydive status”. Select **Settings** on that reminder to return to the switch. This optional hint is off by default. It asks you to check manually and may appear even if Skydive is inactive. It never starts the overlap timer, sends instructions, closes a host or authorizes a quit. Detecting a standalone controller can still trigger a separate reminder.

**The installer and application have no publisher signature.** Windows may show an unknown publisher or SmartScreen warning. Keep system protections enabled. You can build from source below. Use a trusted local directory and keep the original DLLs. This independent project has no affiliation with OpenAI, Tencent or Microsoft.

In PowerShell, compare the result below with the matching filename in `SHA256SUMS.txt` for [the same release](https://github.com/lixon5110/ApplicationIsolationManager/releases/tag/v0.4.0). Change the filename for the ZIP. Stop if they differ. Checksums verify file integrity only.

```powershell
Get-FileHash "$HOME\Downloads\SkydiveWeChatGuard-Windows-Setup.exe" -Algorithm SHA256
```

## Choose what happens

| Guard → On overlap | Behavior |
|---|---|
| Monitor only | Update the tray status. Sound has a separate switch. Right-click to mute for 15 minutes. |
| **Show reminder (default)** | Either launch order works. One reminder per overlap keeps keyboard focus in the active app. Use **Preview reminder** without launching either client. |
| Auto-quit Skydive | Ask the verified standalone controller’s main window to close after you explicitly bind both apps. This can interrupt work. The guard never forces termination. |

**Copy instruction** writes to the Windows clipboard, which may sync across devices. Paste it yourself in ChatGPT → Settings → Integrations → Skydive → Custom instructions → Edit. The guard sends no messages. Masking replaces names in the tray and reminder and hides the reminder’s copy button. Names in the manager, exported rules and Windows remain visible.

### Set up Auto Quit

1. Save your work, then select **Guard → Auto-quit Skydive**. Choose the installed `WeChat.exe` or `Weixin.exe`, followed by `Skydive.exe`, `SkydiveHelper.exe` or `Skydive Helper.exe` with its own main window. A unique running candidate may appear as a suggestion. Filenames alone cannot authorize a quit.
2. Verify the source, path, product, original filename and signing publisher of each app. Both must be local files with version information and signatures that Windows can verify. If both apps are running, confirming can trigger a quit request immediately.
3. If you see **Check quit status**, check control and sharing manually. Unverified identities, ambiguous instances, missing main windows and failed requests lead to a reminder. You also get a reminder if the process remains after 5 seconds. It may have minimized to the tray. A 30-second cooldown prevents repeated requests after a restart.
4. After an update changes either file, check the binding again. Selecting **Show reminder** or **Monitor only** clears both bindings. A sent request cannot be recalled. Closing WeChat never restarts Skydive.

**Auto Quit cannot handle a host-only installation.** Consider the optional host hint above. Polling about every 1.2 seconds can miss the first captured frame or input.

## Add a Computer Use denial for WeChat

1. **Desktop app** — Open **Access rules → Choose EXE…** and select the signed main executable. Verify the X.500 publisher name from its certificate, ProductName and OriginalFilename. Select **Deny**. A product rule without an original filename can cover multiple binaries.
2. **Store app** — Choose **Enter AUMID**. Check the exact registered identifier for your installed edition. You can search Start entries with the following PowerShell command. Only enter the actual `PackageFamilyName!AppId`. Display names, shortcuts and paths are invalid.

```powershell
Get-StartApps | Where-Object { $_.Name -match 'WeChat|Weixin|微信' } | Select-Object Name, AppID
```

3. To preserve normal approvals for other apps, leave **Strict mode** off and deny only the target. Strict mode generates `default_app_access = "deny"` and requires at least one allow rule. That default affects other unlisted apps. Other policies and approvals still apply.
4. Select **View snippet**. Back up the `config.toml` your client actually uses. The default location is `%USERPROFILE%\.codex\config.toml`, or check `CODEX_HOME`. **Manually merge** the rules, avoiding duplicate tables and conflicting values. Review saved approvals separately under Settings → Computer Use → Always allow. Removing an approval does not add a denial.
5. Choose **Check file…** and select the saved local TOML to inspect individual results. Restart the relevant client. [Test](BOUNDARIES.md#english) Computer Use, Skydive text and voice separately with fictional data. Do not send test content to real contacts.

[Signed desktop example](Examples/signed-desktop.toml) · [Store app example](Examples/packaged.toml) · [Strict mode example](Examples/strict.toml)

The examples use fictional identities. Replace them with verified values. A match only describes the selected file. It cannot confirm that a client loaded a rule or that Skydive excludes WeChat. Checks require regular local files up to 1 MiB. Recheck after editing the file or rules, locking the session, sleep or ten minutes. File notifications can arrive late, so explicitly reselect the file after changes.

“Last check matched” covers the listed Windows rules and the global default. Strict mode also flags additional Windows allows. The guard skips macOS rules. It only flags possible conflicts with saved approvals by AUMID or original filename. Review other rules and Always allow separately in the client, especially for renamed programs or missing original filenames.

## Local data and removal

- Preferences live in `%LOCALAPPDATA%\SkydiveWeChatGuard\preferences.xml`. Auto Quit stores paths, signature information and SHA-256 hashes. Verification uses local trust and cached data. It cannot replace an online revocation check. The guard reads no chats or window contents. It has no network uploads, privileged services, drivers or input hooks.
- **Settings → Rule backups** exports only rules and strict mode. Preview the changes when restoring. Undo is available until the next rule edit or exit. Backups cannot authorize Auto Quit or add a startup item.
- The last 100 events stay in memory. CSV exports contain only UTC timestamps and event types. Protect or delete files you export.
- Locking or suspending the session hides reminders. A pending reminder can reappear after a fresh check. If saving fails while you turn on masking, names stay masked for this session. Check the setting again after a restart.
- Before upgrading or removing the guard, turn off **Open at sign-in** and quit from the tray. Uninstall through Settings → Apps → Installed apps, or remove the extracted folder for the portable edition. Delete the preferences directory above to clear settings. Restore your own backup to undo any manual client configuration.

## Build and check

Download the [full source](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-Source.zip). From the repository root on Windows use .NET 10 SDK and PowerShell 7.4 or later. First restore needs NuGet access. Packaging also requires Inno Setup 6.7 or a later 6.x release. The third-party TOML parser includes its [license](Tomlyn-LICENSE.txt).

```powershell
pwsh -NoProfile -File Windows/Tools/Test.ps1
pwsh -NoProfile -File Windows/Tools/Package.ps1
```

The executable is under `Windows\Desktop\bin\Release\net48` and packages appear under `Windows\out`. Verify WeChat sign-in, the actual controller identity, publisher matches and the end of sharing with the installed client versions. See [platform limits](BOUNDARIES.md#english) and [test results](https://github.com/lixon5110/ApplicationIsolationManager/blob/main/Docs/Windows-Results.md).
