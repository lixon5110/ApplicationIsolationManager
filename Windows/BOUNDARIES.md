# Windows 保护范围与实测步骤 · Windows limits and manual tests

[English](#english)

**打开私人聊天前，先结束操作、语音和屏幕共享。** 在 Windows 上，把焦点移出 Skydive 输入框，1 秒内按两次 Esc 可停止当前操作。点 Stop 停止监听，再检查共享状态。移动鼠标只能暂时接管，停下后操作可能恢复。详见 [Skydive 官方指引][sky]。

## 哪些功能可以分别验证

| 功能 | 实际边界 |
|---|---|
| 共存提醒 | 守护工具在当前会话识别下表列出的进程名。名称只能提示可能共存，无法证明正在读屏。仅看到 ChatGPT 或 Codex 宿主时不会请求关闭。内置功能、进程改名或短暂共存都可能漏报。 |
| 自定义指令 | 从 ChatGPT 的 Settings → Integrations → Skydive，或右击任务栏的 Skydive 图标进入 Settings，在 Custom instructions → Edit 粘贴指令。弹窗不代发。指令无法保证视频在采集前已经排除微信。 |
| 自动退出 | 仅在用户明确绑定一对已签名的本地程序后，复核文件和进程实例，向选定的独立控制端主窗口请求关闭。应用可能拒绝、弹出保存框、退回托盘或重启。不会强制终止进程、关闭微信或关闭宿主。更新后若文件变更，请重新核实并绑定。 |
| Computer Use | 核对结果只描述所选文件。另行备份、手动合并到客户端实际加载的配置，再验证。Windows 上的 Computer Use 在前台使用当前桌面。公开说明没有承诺 Skydive 文字和实时语音视频均受同一规则约束。 |

| 用途 | 候选程序 |
|---|---|
| 微信 | `WeChat.exe`、`Weixin.exe` |
| 独立控制端 | `Skydive.exe`、`SkydiveHelper.exe`、`Skydive Helper.exe` |

**如何只拒绝微信。** 对已签名的打包应用使用 `computer_use.windows.aumids`，按[微软指引][aumid]核实完整的注册标识。对有签名的非打包程序使用 `computer_use.windows.exes`，核实证书发布者的 Windows X.500 全名、签名版本信息中的 `ProductName` 和可选的 `OriginalFilename`。同名路径无法代替这些身份字段。仅为目标设 `deny`，保留其他应用原有审批。打开全局默认拒绝会影响未列出的应用。移除 Always allow 只会撤回持久批准。用户配置不能解除组织拒绝。参见[配置参考][config]、[配置格式][schema]和 [Computer Use][cu]。

**系统限制。** Windows 的[截图策略][capture]可以限制受支持的采集方。[窗口捕获排除][affinity]要求窗口属于调用者自身，守护工具无法替微信设置。[UI 自动化][uia]与[输入投递][input]有独立的权限边界，Windows 完整性级别不提供按“来源应用 → 目标应用”配置的全面拒绝。检测与[请求关闭][close]可能晚于首帧或首次输入。工具不会隐藏进程或修改客户端，无法保证通过微信的兼容性检测。

## 真机验收

以下是待执行步骤。请用无敏感内容的桌面、测试账号和无发送功能的本地测试窗口。记录系统构建号、架构、客户端版本、签名及模式。不要记录聊天、截图或完整配置。

| 编号 | 操作 | 验收要点 |
|---|---|---|
| W1 | 先仅启动微信和宿主，切换可选宿主提醒，再分别先开微信、先开独立控制端 | 宿主不会触发退出。仅在弹窗模式且开启宿主提醒时，提示手动核实内置控制状态。独立程序默认每轮共存提醒一次。没有独立候选时记为“未覆盖”。 |
| W2 | 预览提醒，关闭弹窗，切到仅观察，再重启守护工具 | 预览与观察不执行退出，弹窗不应打断当前输入。确认所选模式。 |
| W3 | 无未保存工作时，核实双方发布者，手动绑定后测试共存 | 只有已选控制端收到关闭请求。分别确认进程退出、监听和共享结束。关闭窗口后留在托盘不算退出。 |
| W4 | 测试无可用主窗口、多个候选窗口、更新后身份变化和快速重启 | 无法唯一核验时手动停止。不得误关其他实例、反复关闭或提升权限。 |
| W5 | 先验证两个无敏感信息的测试应用均可操作，再只拒绝其中一个。分开测试 Computer Use、Skydive 文字和语音 | 分别检查视觉随机值、仅 UI 自动化可见的随机值、按钮计数和输入框。拒绝目标被正确读取或更改即该路径失败。允许对照失败则无法判断。没有返回值不能证明没有采集。 |

## English

**Stop control, listening and sharing before opening private chats.** On Windows, press Esc twice within one second **outside the Skydive text box** to stop the current action. Use Stop to end listening and verify screen sharing separately. Moving the mouse temporarily takes over. Actions can resume when you pause. See [Skydive][sky].

- **Detection.** The process names listed above are candidates in the current session. They cannot confirm active capture. An embedded feature, a renamed process or a brief overlap may go undetected. A ChatGPT or Codex host alone never triggers a quit.
- **Instructions.** Open ChatGPT → Settings → Integrations → Skydive, or right-click Skydive on the taskbar and choose Settings. Paste the instruction under Custom instructions → Edit. The reminder sends nothing. Instructions cannot guarantee that live video excludes WeChat.
- **Auto Quit.** After you bind two signed local programs, the utility rechecks their identities and running instances. It can [request a normal close][close] of the selected standalone controller’s main window. The app may decline, prompt, minimize or restart. The utility never forces termination or closes WeChat or the host. Recheck and rebind changed binaries after updates.
- **Computer Use.** For a signed packaged app use `computer_use.windows.aumids` and its exact [registered ID][aumid]. For a signed unpackaged app use `computer_use.windows.exes` with the certificate’s Windows X.500 publisher name, signed `ProductName` and optional `OriginalFilename`. A file path alone cannot identify an app for policy. Deny only the target to preserve other approvals. Global default denial affects unlisted apps. Removing Always allow only revokes a saved approval. Managed denials still apply.
- **Enforcement.** A file check cannot confirm that a client loaded the rules. Back up and manually merge the [configuration][config] using the [schema][schema]. [Computer Use][cu] runs in the foreground on Windows. The public guidance does not guarantee the same policy for Skydive text, voice and live video.
- **System limits.** [Capture policy][capture] controls eligible capture clients. [Window exclusion][affinity] requires the caller to own the window. [UI Automation][uia] and [input][input] have separate privilege boundaries. A tray app cannot impose a comprehensive per-source, per-target block. Detection may follow the first frame or input. The utility does not conceal processes, change either client or guarantee compatibility.

### Manual checks on a test PC

The following checks still need to be run with the actual vendor apps. Use a non-sensitive desktop, test accounts and local windows without a send action. Record OS build, architecture, client versions, signing identities and mode. Avoid recording chats, screenshots or configuration contents.

| ID | Action | What to verify |
|---|---|---|
| W1 | Start WeChat with a host alone, toggle host reminders, then test both launch orders with a standalone controller. | No host quit. Only the optional hint in reminder mode should ask you to check the host. One default reminder per standalone overlap. Record unavailable standalone processes as untested. |
| W2 | Preview and dismiss a reminder, select observation only and relaunch the utility. | No quit from preview or observation. Check keyboard focus and saved mode. |
| W3 | Save work and verify both publishers before binding. Start both apps. | Only the selected controller receives the request. Check process exit, listening and sharing separately. A minimized window is insufficient. |
| W4 | Check a missing main window, ambiguous instances, updated files and rapid relaunch. | Unverified identity calls for manual intervention. No wrong-target close, retry loop or elevation. |
| W5 | Establish that two harmless test apps both work, then deny just one. Test Computer Use, Skydive text and voice separately. | Check a visual token, an accessibility-only token, click count and text input independently. A correct read or change on the denied target fails that path. If the allowed control fails, the test is inconclusive. Silence cannot prove no capture. |

## 系统与运行时 · Runtime

[Skydive][sky] 面向 Windows 10 2004（19041）或更新版本，开放情况取决于账号。建议使用仍获安全更新的 Windows 11。守护工具使用 WPF 和 .NET Framework 4.8。Windows 10 2004 自带 4.8，Windows 11 22H2 起自带支持原生 Arm64 的 4.8.1。Windows Server 2022 自带 4.8，2025 自带 4.8.1。托盘界面需要交互桌面。服务器构建测试不能代替客户端兼容性验证。

[Skydive][sky] lists Windows 10 version 2004 (19041) or later, subject to account rollout. Prefer a serviced Windows 11 release. The WPF utility targets [.NET Framework 4.8][runtime], included with Windows 10 2004. Windows 11 22H2 and later include [4.8.1 with native Arm64 support][arm]. Windows Server 2022 includes 4.8 and Server 2025 includes 4.8.1. The tray requires an [interactive desktop][server]. [AnyCPU][cpu] describes a build target. A server build alone cannot establish Windows client or Arm64 compatibility.

[sky]: https://learn.chatgpt.com/docs/features/skydive
[cu]: https://learn.chatgpt.com/docs/computer-use
[config]: https://learn.chatgpt.com/docs/config-file/config-reference
[schema]: https://learn.chatgpt.com/docs/config-schema.json
[aumid]: https://learn.microsoft.com/en-us/windows/configuration/store/find-aumid
[capture]: https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-privacy#letappsaccessgraphicscaptureprogrammatic
[affinity]: https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-setwindowdisplayaffinity
[uia]: https://learn.microsoft.com/en-us/windows/win32/winauto/uiauto-securityoverview
[input]: https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-sendinput
[close]: https://learn.microsoft.com/en-us/dotnet/api/system.diagnostics.process.closemainwindow?view=netframework-4.8
[runtime]: https://learn.microsoft.com/en-us/dotnet/framework/install/on-windows-and-server
[arm]: https://learn.microsoft.com/en-us/dotnet/framework/whats-new/#whats-new-in-net-framework-481
[cpu]: https://learn.microsoft.com/en-us/dotnet/csharp/language-reference/compiler-options/output#platformtarget
[server]: https://learn.microsoft.com/en-us/windows-server/get-started/install-options-server-core-desktop-experience
