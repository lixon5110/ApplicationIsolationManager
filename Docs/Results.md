# Skydive 微信守护 0.4.0 · macOS 验证记录

**测试使用合成应用、临时配置和独立偏好。没有登录真实微信或运行真实 Skydive。** 本记录无法证明微信与 Skydive 兼容、互不可见，或读屏、辅助功能、键鼠输入已经被阻断。

## 可复现的记录

- [macOS 26 构建与测试](https://github.com/lixon5110/ApplicationIsolationManager/actions/runs/50646880965) · [对应代码](https://github.com/lixon5110/ApplicationIsolationManager/commit/e2d4801c0c313fb8e56a880e0f762a2b5efb6341) · [主分支各次运行](https://github.com/lixon5110/ApplicationIsolationManager/actions/workflows/macos.yml?query=branch%3Amain)
- 2026-12-20，GitHub 托管 Apple Silicon Mac，macOS 26.7.3（25G342），Xcode 26.6，Apple Swift 6.3.3。通过 139 项 Swift 测试和 14 项 Python 测试。安装包检查另行执行。
- Linux x86_64，Swift 6.1.3，以 Debug 和 Release 复测其中 65 项跨平台用例，全部通过。发布前补充 PID 复用、稀疏时间及大小写回归断言。LLVM 在 Debug 中记录 `Sources/IsolationCore` 七个文件的 821 个可执行行，执行 815 行，行覆盖率 99.27%。不含 AppKit、SwiftUI、签名驱动或第三方依赖。
- 两个 Examples 文件经 Draft 7 校验器对照 [OpenAI 配置 schema](https://learn.chatgpt.com/docs/config-schema.json) 检查，均通过。分别把一条决定换成无效值后都被拒绝。这只确认配置的格式。

## 具体检查

| 套件 | 用例数 | 观察内容 |
|---|---:|---|
| PolicyTests | 9 | 精确 ID、冲突、默认规则、排序和损坏存档 |
| MonitorTests | 7 | 名称候选、前台、实例计数、告警去重与日志容量 |
| SessionTests | 9 | 共存时长、静音、角色优先级、多实例、筛选、前台排序 |
| ExportTests | 4 | 示例逐字比较、已存在文件、保留名称、符号链接 |
| ConfigurationTests | 10 | TOML 解析、默认范围、冲突、缺项试合并、大小限制 |
| ReviewTests | 8 | 逐项结果、无关信息剔除、文件替换、管道和目录、共存变化 |
| BackupTests | 5 | 备份结构、损坏拒绝、恢复差异及影响范围 |
| GuardPairTests | 13 | 先开任一应用、宿主排除、精确微信 ID、重复实例、绑定约束、目标选择 |
| DesktopTests | 3 | 偏好隔离、损坏恢复、实际启动两个自带窗口并观察 NSWorkspace |
| MenuTests | 5 | 状态栏和窗口、遮挡、静音、工具栏、编辑重入、激活策略 |
| InteractionTests | 4 | 定位、草稿、遮挡、撤销与文件核对 |
| ReviewInteractionTests | 6 | 文件改写与替换、超时、回拨、旧监听、备份预览及撤销 |
| GuardTests | 15 | 弹窗去重、模式持久化、绑定无效、请求失败与超时、冷却、关闭提示后保留风险、实际面板和测试进程 |
| RenderingTests | 1 | 多个合成视图的尺寸、深浅色、显示回退、长名单、紧凑窗口和自动退出设置 |
| AlertSafetyTests | 7 | 非激活窗口、遮挡文案、屏幕切换、恢复与已确认提醒 |
| DispatchTests | 4 | 核验期间撤销授权、实例变动、超时、单实例锁与符号链接 |
| GuardSafetyTests | 14 | PID 与启动时间、稀疏快照、系统时间跳变、重启去重与前台节流 |
| PreflightTests | 8 | 检查页区分宿主、未核实、文件冲突、暂停与身份遮挡 |
| SignedAppTests | 7 | 证书要求与角色区分、路径约束、动态身份拒绝与候选复核 |
| Python 标准库测试 | 14 | CLI 退出码、读写边界、非法配置、差异和隐私 |

## 哪些路径在 Mac 上实际运行过

1. **菜单栏与弹窗。** 创建实际 NSStatusItem、NSPopover 和非激活式 NSPanel。断言提醒出现、不会成为键盘主窗口。遮挡名称后旧面板退出，标题变为通用提示，关闭后同一轮不反复弹出。简体中文和英文分别通过独立的本机测试宿主检查。实际创建“打开微信前检查”面板，检查仅有宿主时的文案、窗口非激活状态和提醒区域尺寸。
2. **正常退出。** 测试进程启动自带的 `AIM Control.app`，用本次 PID 和应用标识找到实例，待启动完成后调用 `NSRunningApplication.terminate()`，验证该测试进程在时限内结束。正式版的绑定检查会拒绝这个测试应用。其余请求结果使用可控的测试函数模拟，包括未受理、接受后仍运行、快速重启和撤销自动模式。没有用任意第三方应用代替真实控制端。
3. **权限与 Dock。** 检查两版主程序和两个测试窗口的 arm64 架构、签名、标识和权限。标准版仅有沙盒、用户选定文件读写权限。自动退出版没有额外 entitlement，未启用应用沙盒。测试窗口只启用沙盒。标准版以菜单栏和 `--settings` 启动，自动退出版以 `--settings` 启动，进程激活策略均为 `.accessory`。标准版和两个测试进程短时并行。再次直接运行同一 AutoQuit 可执行文件，确认新副本退出，原副本继续运行。
4. **分发文件。** 用 `hdiutil` 验证两个 DMG，分别只读挂载。检查 Applications 快捷方式、包签名及逐文件一致性。解开两个 ZIP 和测试包，核对程序、语言资源、许可证、文档、架构和压缩包路径。只有 AutoQuit 构建包含目标签名核验路径。两个顶层指南检查九个固定资源名，Windows 两份指南各检查四个。所有本地文件链接都核对存在性。

[待机](Images/idle.png) · [共存](Images/panel.png) · [遮挡](Images/private.png) · [弹窗](Images/reminder.png) · [遮挡后的弹窗](Images/reminder-private.png) · [自动退出设置](Images/auto-settings.png) · [应用](Images/rules.png) · [深色](Images/rules-dark.png) · [编辑](Images/editor.png) · [缺项核对](Images/audit.png)

[打开微信前检查](Images/preflight.png) · [英文检查页](Images/preflight-en.png) · [仅宿主提醒](Images/host.png) · [Windows 双架构记录](Windows-Results.md)

## English

The [macOS 26.7.3 run](https://github.com/lixon5110/ApplicationIsolationManager/actions/runs/50646880965) passed 139 Swift tests and 14 Python tests on Apple Silicon. It exercised both menu bar editions, the no-Dock policy, a simultaneous second launch, a nonactivating reminder, a bilingual preflight sheet, policy parsing, and both mounted disk images. A test host requested normal termination only of its own fixture. The release driver rejects that test identity. The asynchronous tests used simulated signatures, process changes, stale preferences and cancellation. No real WeChat or Skydive session, account, screen contents or input stream was used.

## 尚待验证

- 真实微信的登录、更新、共存兼容性，Skydive 是否有可独立识别的签名应用，绑定的证书归属、真实退出与重启，以及授权和共享的结束状态，都需要在对应版本中实测。按[验收矩阵](Validation.md)分开验证 Computer Use、Skydive 文字和语音、屏幕、AX 和键鼠路径。
- 托管 Mac 启用了降低透明度和减少动态效果，测试宿主未获得前台键盘焦点。自定义玻璃分支和实色回退均已渲染。普通透明度下的折射与动态效果、实际键盘和旁白操作、多屏、睡眠及注销重登后的登录项尚待真机观察。
- 构建使用临时签名，没有 Developer ID 或 Apple 公证。签名检查通过也可能被 Gatekeeper 阻止。请保留系统安全设置。

## English summary

On an Apple Silicon Mac with macOS 26.7.3, 80 Swift tests and 10 Python tests passed. The suite checked the menu bar, a nonactivating reminder, preferences, both installers, and a normal quit of a test app started by the suite. The production binding rejects that test app. Simulations covered failure, timeout and relaunch behavior. Real WeChat and Skydive were not tested. There is no evidence of enforced screen, accessibility or input isolation. Both builds use ad hoc signatures and lack Apple notarization. See the [English setup and validation guide](../README.en.md).
