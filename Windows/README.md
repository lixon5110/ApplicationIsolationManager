# Skydive 微信守护 · Windows

**[下载安装程序](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-Windows-Setup.exe)** · [免安装 ZIP](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-Windows.zip) · [校验值](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SHA256SUMS.txt) · [English](README.en.md) · [所有版本](https://github.com/lixon5110/ApplicationIsolationManager/releases)

0.4.0 · Windows 10 版本 2004（19041）及以上或 Windows 11 · 简体中文 / English

微信与独立的 Skydive 程序同时运行时，右下角弹出一次 **“Skydive，请勿操作微信”**。可以复制提醒文字，也可以主动绑定两款程序，改为请求 Skydive 正常退出。Windows 版在同一个程序中提供三种模式。

> [!IMPORTANT]
> 弹窗只在本机显示。工具不能阻止读屏、Windows UI 自动化或输入，也不能隐藏进程或保证两个客户端兼容。打开敏感聊天前，请停止控制、语音和共享。在 **Skydive 输入框以外**，1 秒内连按两次 Esc 停止当前操作。再单独确认语音和屏幕共享已结束。

## 安装与启动

1. 推荐使用仍获安全更新的 Windows 11。程序为 WPF 桌面应用，使用系统自带的 .NET Framework 4.8 或 4.8.1。普通使用无需管理员权限、Python、Visual Studio 或额外 .NET SDK。
2. **安装版**运行 `SkydiveWeChatGuard-Windows-Setup.exe`，选择语言并按提示完成。默认装入当前用户的 `%LOCALAPPDATA%\Programs\SkydiveWeChatGuard`。从开始菜单打开“Skydive 微信守护”或“Skydive Guard for WeChat”。
3. **免安装版**把 `SkydiveWeChatGuard-Windows.zip` 完整解压到固定的本地目录，打开 `SkydiveWeChatGuard\SkydiveWeChatGuard.exe`。请把 EXE、配置和两个 DLL 保留在一起。两种方式任选其一。
4. 点击窗口右上角关闭按钮可收起到托盘。点击任务栏右侧的守护图标查看状态，右击可设置、静音或退出。找不到图标时请展开隐藏图标，或再次打开应用。重新打开会唤起原窗口。
5. 在“偏好设置”可改语言、启用登录时启动、提示音或名称遮挡。登录启动只显示托盘图标。按 Ctrl+1 到 Ctrl+4 切换四个页面，按 Esc 收起窗口。

**安装版和免安装版共用当前用户的设置。** 卸载或删除免安装目录后，原有绑定仍会保留。重装或换用另一版本后，如果已绑定的微信和 Skydive 同时运行并通过核验，守护工具可能立即请求 Skydive 退出。若要撤销授权，请在卸载或切换前选择“守护 → 弹窗提醒”，确认“关闭并解除绑定”。删除访问规则不会撤销自动退出授权。

**若提示保存失败，撤销只在本次运行有效。** 下次启动可能恢复旧授权。请先停用 Skydive，检查文件权限，再重新启动守护工具，检查并保存设置。

**只看到“仅宿主”时**，选择“弹窗提醒”，在“偏好设置”开启“微信与 ChatGPT 或 Codex 同时运行时也提醒”。再打开微信与任一宿主，确认收到“请确认 Skydive 状态”。点击这条提醒的“设置”可直接返回偏好设置。此选项默认关闭，只提示手动检查。即使没有启用 Skydive，也可能触发。它不会启动共存计时、发送指令、关闭宿主或授权退出。实际发现独立控制端时会另行提醒。

**安装程序和可执行文件尚未使用发行者证书签名**，Windows 可能显示“未知发布者”或 SmartScreen 提醒。请保留系统安全保护，按需用下方源码自行编译。请勿从陌生目录加载替换过的 DLL。独立开发，与 OpenAI、腾讯和微软无隶属关系。

在 PowerShell 中核对已下载文件，将输出与[同一发行版本](https://github.com/lixon5110/ApplicationIsolationManager/releases/tag/v0.4.0)的 `SHA256SUMS.txt` 同名行比较。ZIP 用户请替换文件名。不一致时停止安装。校验值只用于检查完整性。

```powershell
Get-FileHash "$HOME\Downloads\SkydiveWeChatGuard-Windows-Setup.exe" -Algorithm SHA256
```

## 选择处理方式

| 守护 → 同时运行时 | 行为 |
|---|---|
| 仅查看 | 更新托盘状态。提示音有独立开关，可右击静音 15 分钟 |
| **弹窗提醒，默认** | 任一启动顺序均可。同一轮只显示一次，不抢键盘焦点。可在不运行两款客户端时点“预览提醒” |
| 自动退出 Skydive | 只有明确绑定且核验成功时才向独立控制端主窗口请求正常关闭，可能中断任务。不会强制退出 |

**复制指令**只写入系统剪贴板，可能跨设备同步。可以自行粘贴到 ChatGPT → Settings → Integrations → Skydive → Custom instructions → Edit。工具不会自动发消息。开启名称遮挡后，托盘和提醒改用通用名称，弹窗隐藏复制按钮。管理窗口、导出的规则、Windows 上的程序名称仍可见。

### 启用自动退出

1. 保存正在进行的任务，打开“守护 → 自动退出 Skydive”。核对后依次选择本机的 `WeChat.exe` 或 `Weixin.exe`，以及具有独立主窗口的 `Skydive.exe`、`SkydiveHelper.exe` 或 `Skydive Helper.exe`。正在运行的唯一候选可作为选择提示。文件名仅用于发现候选。
2. 确认程序来源、实际路径、产品、原始文件名和签名发布者。双方都需要 Windows 可核验的签名、版本信息和本地文件。如果两款应用已打开，确认可能立即发出关闭请求。
3. 当看到 **退出需检查**，请手动检查控制与共享。身份不明、无法唯一确定绑定实例、没有可关闭的主窗口或请求失败会退回提醒。发出请求 5 秒后仍运行也会提醒。客户端可能缩到托盘。30 秒内重启不会反复请求退出。
4. 客户端升级改变文件内容后，在“查看绑定”中重新核实。切换回“弹窗提醒”或“仅查看”会清除绑定，已经发出的请求无法撤销。退出微信后不会重启 Skydive。

**只看见 ChatGPT 或 Codex 时无法自动退出。** 可改用上文的宿主提醒。监测间隔约 1.2 秒，不保证在首帧或第一次输入前发现共存。

## 给微信添加 Computer Use 拒绝规则

1. **桌面版**在“访问规则 → 选择 EXE…”打开微信的已签名主程序。核对签名证书中的 X.500 名称、ProductName 和 OriginalFilename，点“拒绝访问”。没有原始文件名的产品级规则可能匹配不止一个 EXE。
2. **商店应用**改用“输入商店应用 ID”。从系统核实完整的注册 AUMID。可在 PowerShell 使用下方命令查找开始菜单条目。请核实对应安装渠道，只使用实际的 `PackageFamilyName!AppId`，不要填显示名称、快捷方式或路径。

```powershell
Get-StartApps | Where-Object { $_.Name -match 'WeChat|Weixin|微信' } | Select-Object Name, AppID
```

3. 若要尽量保留其他应用现有的审批流程，请关闭严格模式，仅添加需要拒绝的项。严格模式会生成 `default_app_access = "deny"`，至少要有一个允许项。该默认值会影响其他未列明的应用。允许项仍受其他策略和审批约束。
4. 点“查看片段”，先备份客户端实际使用的 `config.toml`。默认位置为 `%USERPROFILE%\.codex\config.toml`，也可能由 `CODEX_HOME` 指定。**自行合并**所需规则，避免重复表头和相互冲突的值。已保存审批可在 Settings → Computer Use → Always allow 单独查看。移除保存的审批不会自动添加拒绝项。
5. 点“核对文件…”选择保存后的本地 TOML，确认逐项结果。重新启动相应客户端，按[验证步骤](BOUNDARIES.md)用虚构内容分别测试 Computer Use、Skydive 文字与语音功能。不要向真实联系人发送测试内容。

[桌面规则示例](Examples/signed-desktop.toml) · [商店应用示例](Examples/packaged.toml) · [严格模式示例](Examples/strict.toml)

示例使用虚构身份，不可照抄为微信规则。核对结果只能说明所选文件中的声明，不保证客户端加载了规则或 Skydive 已隔离微信。只接受不超过 1 MiB 的本地普通文件。修改文件、编辑规则、会话锁定、休眠或十分钟到期后需要重新核对。文件事件可能延迟，请在改动后主动重新选择。

“上次核对一致”只覆盖本机列出的 Windows 规则和全局默认值。严格模式还会提示额外的 Windows 允许项。工具不核对 macOS 规则，已保存审批只能按 AUMID 或原始文件名提示可能的冲突。请在客户端单独检查其他规则及 Always allow，尤其是程序更名或缺少原始文件名时。

## 本地数据与卸载

- 偏好写入 `%LOCALAPPDATA%\SkydiveWeChatGuard\preferences.xml`。自动退出绑定包含程序路径、签名信息和 SHA-256 摘要。签名核验只使用本地信任和缓存，无法代替在线吊销检查。工具不读取聊天或窗口内容，没有网络上传、特权服务、驱动或输入钩子。
- “偏好设置 → 规则备份”只导出应用规则和严格模式。恢复时预览增删差异，可在下一次编辑规则或退出前撤销。不会导入退出授权或登录启动项。
- 事件只在内存中保留最近 100 条。CSV 导出只有 UTC 时间和事件类型。请妥善保存或删除手动导出的文件。
- 锁屏或休眠会收起提醒。恢复后只在仍需处理时恢复未关闭的提醒。若开启名称遮挡时无法保存设置，本次运行仍会遮挡，重启后请再次检查。
- 更新或卸载前，关闭登录时启动并右击托盘图标退出。安装版从“设置 → 应用 → 已安装的应用”卸载，免安装版移除解压目录。如需清空偏好，再删除上述本地设置目录。如需撤回手动添加的配置，请恢复自己的备份。

## 开发与验证

下载[完整源码](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-Source.zip)。从源码根目录使用 Windows、.NET 10 SDK 和 PowerShell 7.4 或更新版本。首次还原需要 NuGet。制作安装包另需 Inno Setup 6.7 或更新的 6.x 版本。第三方 TOML 解析器随附[许可证](Tomlyn-LICENSE.txt)。

```powershell
pwsh -NoProfile -File Windows/Tools/Test.ps1
pwsh -NoProfile -File Windows/Tools/Package.ps1
```

程序生成于 `Windows\Desktop\bin\Release\net48`，分发包生成于 `Windows\out`。真实微信登录、实际控制端身份、签名匹配和共享是否停止须在对应版本单独验证。详见[技术边界](BOUNDARIES.md)和[测试记录](https://github.com/lixon5110/ApplicationIsolationManager/blob/main/Docs/Windows-Results.md)。
