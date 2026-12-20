# 应用隔离助手 · Application Isolation Manager

适用于 **macOS 26 / Apple Silicon** 的本地菜单栏原型。用于发现微信等敏感应用与 Skydive、Codex 或 ChatGPT 可能共存的情况，编写 Computer Use 规则并用合成窗口验证实际边界。

> **无法保证微信对 Skydive 不可见或不可操作。** 图标反映应用匹配情况。它无法证明 TCC 已撤销、Skydive 画面已过滤、辅助功能已被拒绝或模拟输入已被拦截。保密是硬性要求时，请先停止会话并确认已停止共享，再显示真实内容。

[技术可行性、限制与官方依据](Docs/Feasibility.md) · [验证流程](Docs/Validation.md)

## 使用

1. 构建后将 `IsolationMenu.app` 放入“应用程序”目录，打开菜单栏的窗口图标。发生共存时图标为三角形，配置异常或目标未核实时可能显示问号。点“规则与日志”。
2. 在“名单”中核实微信的精确 Bundle ID。预设 `com.tencent.xinWeChat` 仅为示例。可从运行列表选取或手动添加。要调整同一 ID 的类别或大小写，先移除旧项。按需添加实际控制端的 Bundle ID 到“观察控制端”。
3. “拒绝目标”用于本地共存提醒及生成拒绝规则。默认只输出拒绝项。严格模式会额外拒绝其他应用，只列出的“允许例外”可继续常规审批。此模式至少需要一个允许例外。观察项永不导出。
4. “Computer Use”页可预览、另存新片段。先在测试窗口验证产品版本，备份个人配置，再手动合并到实际使用的 `$CODEX_HOME/config.toml`。已有相同表时合并键，避免重复表。重新启动客户端后分别验证 Computer Use、Skydive 文字与语音模式。**导出不会自动应用，规则能否覆盖 Skydive 尚未确认。**
5. “偏好设置”中可选择提示音和登录自启。首次注册可能要求在系统设置批准。可随时关闭。仅在明确匹配或出现候选身份时发出提示，无法覆盖没有向系统注册为应用的 helper。

## 在 Mac 构建

需要 Apple Silicon、macOS 26、含 macOS 26 SDK 的 Xcode 26 及命令行工具。无第三方 Swift 依赖。在仓库目录执行：

```sh
swift test --disable-swift-testing
Scripts/build-macos.sh
open Artifacts/ApplicationIsolationManager/IsolationMenu.app
```

也可用 Xcode 打开 `Package.swift` 阅读和调试。登录项、LSUIElement 和沙盒以打包后的应用为准。输出还包括 `AIM Target.app` 和 `AIM Control.app` 两个独立的测试应用，正常使用无须启动。构建脚本仅签署本项目产物，默认临时签名（ad hoc）。如需稳定签名可设置 `SIGN_IDENTITY` 为自己钥匙串中的签名身份。分发还需要 Developer ID 签名和公证。来自 CI 的构建未公证，若系统阻止打开，请在本机从源码构建。无需改变 Gatekeeper、SIP 或启动安全性。

## 权限与实现

- `IsolationCore` 负责规则校验、确定性 TOML 输出、共存判断和内存日志。Linux 也可用 Swift 6 运行核心测试。
- `IsolationMenu` 使用 SwiftUI、NSWorkspace 与 SMAppService。应用沙盒仅额外允许访问用户选择的文件。只通过保存面板新建片段，不读写第三方应用数据库。规则保存在本地偏好设置中。日志最多 100 条，只记录事件类型和时间，退出清空。
- `AccessCanary` 提供仅像素、仅辅助功能标记、点击计数和无发送功能的输入框。每轮使用随机测试值。
- 管理器不请求屏幕录制、辅助功能、输入监控、自动化、麦克风或完全磁盘访问权限。无录制、注入、进程隐藏、键盘钩子、强制退出第三方应用或联网功能。

卸载前先在偏好设置关闭登录自启。删除本项目应用不会撤回手动合并的规则，需要在原配置中单独恢复。
