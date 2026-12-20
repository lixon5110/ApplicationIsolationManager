# Windows 0.4.0 · 验证记录与实现说明

[下载与安装](../README.md#windows) · [中文使用说明](https://github.com/lixon5110/ApplicationIsolationManager/blob/v0.4.0/Windows/README.md) · [手动验收 W1–W5](https://github.com/lixon5110/ApplicationIsolationManager/blob/v0.4.0/Windows/BOUNDARIES.md#真机验收) · [English](#english)

**x64 和 Arm64 上的构建、安装、启动、交互和卸载检查均通过。** 测试使用守护工具本身、自建窗口和模拟数据，未登录真实微信或运行真实 Skydive。结果无法证明控制端不会读屏、获取 UI 元素或发送输入。请勿用私人聊天做实验。

## 运行环境与范围

2026-12-20，[GitHub Actions 运行 50646880965][run] 在两台 Windows 托管机器上测试了提交 [`e2d4801`][commit]。两台机器均用 .NET SDK 10.0.405 和锁定的 NuGet 依赖编译 Release 版，构建均为零警告、零错误。WPF 应用面向 .NET Framework 4.8，使用 AnyCPU，关闭了 Prefer32Bit。

| 系统 | 应用实际运行架构 | 安装包与免安装 ZIP |
|---|---|---|
| Windows Server 2025 Datacenter · 26100 | 原生 x64 | 生成两份文件，核对内容，验证安装、启动和卸载 |
| Windows 11 Enterprise · 26200 | 原生 Arm64 | 下载同一份安装包和 ZIP，用本机独立构建的结果核对内容，重复安装、启动和卸载 |

两台机器记录的安装包和 ZIP 的 SHA-256 分别一致。使用 `IsWow64Process2` 检查应用进程，系统架构分别为 `0x8664` 和 `0xAA64`，来宾架构均为 `0x0000`。安装程序本身可能使用 Windows 提供的兼容层。下载后请按[对应发行版][release]的 `SHA256SUMS.txt` 核对。

**每种架构均通过以下三组断言。** 同一套逻辑在两台机器上重复执行，打包脚本另行检查文件、快捷方式与卸载结果。

| 组别 | 每台机器通过的断言数 | 组成 |
|---|---:|---|
| 核心逻辑 | 203 | 状态机 123、Windows 规则 35、设置与备份 45 |
| Windows 与 WPF | 543 | 进程与签名 17、自建窗口 17、启动与单实例 7、会话 90、登录快捷方式 6、交互与布局 406 |
| 分发包启动 | 21 | 解压版、英文安装版和中文安装版各 7 条 |

## 测试内容

| 范围 | 验证内容 |
|---|---|
| 状态与退出 | 两种启动顺序、单次提醒、仅查看、宿主与独立程序区分、未绑定助手先启动、重复实例、启动宽限、请求失败、5 秒超时、30 秒冷却、时钟回拨、旧请求失效、核验期间撤销授权、微信单独重启、短暂漏报与退出请求日志去重 |
| 宿主提醒 | 模拟微信与 ChatGPT 或 Codex 同时运行，检查默认关闭、仅弹窗模式生效、同轮只提示一次、无提示音、不计独立共存时间、不发退出请求。开启名称遮挡后，点击提醒的“设置”能从托盘打开偏好设置，宿主开关仍为开启 |
| 进程和签名 | 实际枚举当前会话的测试进程与窗口，检查启动时间、可执行路径和过期 PID。使用 Windows 本地信任策略核验微软签名程序，单独核对摘要。发布代码拒绝无签名测试程序和构造的绑定。测试代码另外对自己创建的测试窗口发出正常关闭请求，确认另一个窗口仍在 |
| 常驻与交互 | 启动实际 EXE，检查后台启动无可见主窗口，再启动时原实例打开窗口、第二个进程退出。检查右键菜单可重复打开、关闭后重开托盘面板、隐藏主窗口保留托盘、提醒有 `WS_EX_NOACTIVATE` 标志、模拟会话恢复后重新核对未确认提醒、切换语言与名称遮挡 |
| 规则和配置 | 接受两类身份、拒绝无效输入、跨页保留草稿、修改或删除要确认、严格模式须保留允许项、只读片段、文件中相反决定、额外允许项和已保存审批。测试文件类型、大小、路径、已打开句柄、并发写入、替换通知、过期与锁屏失效 |
| 偏好与事件 | 损坏偏好不会开启自动退出，持久化失败时本次会话可关闭自动退出或开启名称遮挡。验证规则备份、撤销恢复、日志上限和清空行为 |
| 分发 | 核对 ZIP 中全部 11 个文件的名称和 SHA-256。从含中文和空格的路径启动解压副本。中英文分别全新静默安装、启动和卸载。英文场景保留默认选项，无桌面快捷方式，卸载删除本副本的登录项。中文场景勾选桌面快捷方式，卸载保留另一份免安装副本的登录项。两者均核对开始菜单与快捷方式目标、已安装文件和卸载清理 |
| 界面 | 每台机器用应用自己的 WPF 视图树生成中文、英文各 18 张图。检查浅色、深色、对比色、紧凑窗口滚动条的滑块尺寸及能否滚到底部。图像使用 1.5 倍或 2 倍渲染和云母背景的实色回退色。未截取桌面或聊天内容 |

另在本地用 [OpenAI 配置格式][schema] 做了 Draft 7 校验。Windows 的三个示例和 macOS 的两个示例全部通过，逐份把 `deny` 换为非法值后，五份均被拒绝。此项检查只验证声明格式。客户端是否加载配置、保存的审批及 Skydive 语音视频是否受约束，需要分开验证。

## 系统架构与技术取舍

| 组件 | 技术和职责 | 实现难度 |
|---|---|---|
| Windows/Desktop | WPF 窗口、WinForms NotifyIcon、DWM 系统材质和高对比度回退，使用本地互斥量与事件保持单实例。后台枚举与主线程界面分开 | 中 |
| Windows/Core | 状态机按单调时间去重、超时和限制重试。Tomlyn 解析 TOML，只保留用户的本地规则和核对结论。XML 偏好和规则备份采用不同结构 | 中 |
| Windows/Platform | 枚举进程名，只对当前会话的候选程序做进一步检查。发出请求前保留进程和文件句柄，复核会话、启动时间、路径、WinVerifyTrust、证书主体、版本、SHA-256 和窗口归属。采用 `Process.CloseMainWindow()` 请求正常退出 | 高，更新、托盘、重启、多进程均会影响判断 |
| 客户端授权 | 由客户端实施 Computer Use 规则。配置核对器没有对方的读屏、UI 自动化或事件授权控制权 | 需要客户端配合，普通托盘工具无法强制实现全面按应用隔离 |

## 仍待验证

- **真实客户端。** 需要确认实际进程名、签名和发布者、微信登录与更新、宿主检测，以及对已核验的独立 Skydive 请求退出后，控制、语音和共享是否真的结束。
- **目标系统。** Windows 10、Windows 11 x64 客户端、混合 DPI 多显示器、真实锁屏与休眠、系统高对比度和读屏软件还需要实机验证。
- **安装与更新。** 尚未手动操作安装向导，未验证覆盖升级、跨语言升级或程序运行时安装与卸载。安装程序和应用均未使用发行者证书签名。

## English

[Windows user guide](https://github.com/lixon5110/ApplicationIsolationManager/blob/v0.4.0/Windows/README.en.md) · [Manual checks W1–W5](https://github.com/lixon5110/ApplicationIsolationManager/blob/v0.4.0/Windows/BOUNDARIES.md#manual-checks-on-a-test-pc) · [Release files and checksums][release]

**Both Windows jobs passed.** On December 20, 2026, [GitHub Actions run 50646880965][run] tested [`e2d4801`][commit] on Windows Server 2025 Datacenter build 26100 x64 and Windows 11 Enterprise build 26200 Arm64. Both used .NET SDK 10.0.405, locked dependencies and a Release build of the AnyCPU WPF app targeting .NET Framework 4.8. Neither build produced warnings or errors.

Each machine passed **203 core assertions**, **543 Windows and WPF assertions**, and **21 additional launch assertions** across the extracted ZIP and the English and Chinese installations. The x64 job built the ZIP and per-user installer. The Arm64 job downloaded those exact files and checked the payload against its own build. SHA-256 values matched on both machines. `IsWow64Process2` showed the app running natively on each architecture. The installer itself may run under Windows compatibility support.

| Area | What the checks established |
|---|---|
| Install and launch | All 11 ZIP files matched. The guard launched from a path containing spaces and Chinese characters. A second launch opened the original tray instance. Both fresh silent installations verified shortcuts and uninstall. Removing the installed guard deleted its own sign-in shortcut and preserved a portable copy’s shortcut in a separate test. |
| Request safeguards | A WeChat restart or a missed process scan does not resend an accepted or rejected request to the same observed controller. The request log counts actual dispatches. |
| Reminders | Simulated host observations exercised opt-in behavior, deduplication, masking and the reminder’s Settings link. Host hints caused no sound, overlap timer or quit request. A standalone controller could still trigger a separate reminder. |
| Identity and quit requests | Windows enumerated test-owned processes and windows and verified a Microsoft-signed file. Shipping code rejected unsigned programs and fabricated bindings. A separate test requested a normal close only on a test-owned window. Simulated sessions covered timeouts, cooldowns and withdrawn consent. |
| Configuration | Checks covered rule editing, conflicting decisions, cached approvals, live file changes, backups and failed saves. A separate local [schema check][schema] accepted all five Windows and macOS examples and rejected all five after an invalid value replaced `deny`. |
| UI | Each machine rendered 18 views per language using the app’s WPF tree, synthetic data and an opaque backdrop. Tests checked the compact scrollbar and verified that scrolling could reach the bottom. No desktop or chat screenshots were taken. |

**Real WeChat and Skydive have not been tested.** Verify process names, host detection, signing identities, login, updates, control, sharing and voice on a non-sensitive desktop. A matching file or a normal close request cannot establish screen or input isolation.

Windows 10, Windows 11 x64 client systems, mixed-DPI displays, physical lock and sleep transitions, system high contrast and screen readers still need hands-on checks. The interactive wizard, in-place or cross-language upgrades and setup or removal while the app is running remain untested. The installer and executable have no publisher signature.

[run]: https://github.com/lixon5110/ApplicationIsolationManager/actions/runs/50646880965
[commit]: https://github.com/lixon5110/ApplicationIsolationManager/commit/e2d4801c0c313fb8e56a880e0f762a2b5efb6341
[release]: https://github.com/lixon5110/ApplicationIsolationManager/releases/tag/v0.4.0
[schema]: https://learn.chatgpt.com/docs/config-schema.json
