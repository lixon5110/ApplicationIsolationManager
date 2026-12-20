# 应用隔离助手

**macOS 26，Apple Silicon，版本 0.2.0**。在菜单栏查看微信与 Skydive 是否同时运行，准备针对微信的 Computer Use 拒绝规则，只读核对自己选择的配置文件。支持深色模式和系统液态玻璃。

> **助手无法强制阻止 Skydive 读取或操作微信，也不会让微信检测不到其他进程。** 菜单栏显示运行情况。文件核对一致也不能证明屏幕、辅助功能或输入已经隔离。含敏感内容时，请先停止控制会话和共享，再打开微信。使用 Skydive 时，1 秒内按两次 Esc 可以停止当前操作，还需要分别确认语音和共享已停止。

[可行性与官方依据](Docs/Feasibility.md) · [交互设计](Docs/Design.md) · [实测记录](Docs/Results.md) · [验收步骤](Docs/Validation.md)

![微信与控制端同时运行的菜单弹窗，合成数据](Docs/Images/panel.png)

<details>
<summary>查看应用详情、深色模式和配置核对</summary>

![应用管理](Docs/Images/rules.png)

![深色模式](Docs/Images/rules-dark.png)

![核对配置](Docs/Images/audit.png)

截图来自托管 Mac 上的合成应用测试。运行器启用了降低透明度，系统控件会因窗口焦点和辅助功能设置而变化。

</details>

## 安装与打开

从 [GitHub Actions](https://github.com/lixon5110/ApplicationIsolationManager/actions/workflows/macos.yml) 选择 main 最近一次通过的运行。日常使用下载 `AIM-Menu-arm64.zip`，将解压出的 `IsolationMenu.app` 放入“应用程序”目录。完整测试包 `AIM-macOS-arm64.zip` 另外提供两个独立的演示应用、示例和核对脚本。演示应用有自己的 Dock 图标，日常不用启动。

构建产物采用临时签名，未经过 Apple 公证。若系统阻止打开，请使用下方的源码构建方法。无需关闭 Gatekeeper、SIP 或系统安全机制。

启动后看屏幕右上角。主程序保持菜单栏模式，打开设置也不显示 Dock 图标。若菜单栏空间不足，从访达再次打开主程序能调出管理窗口。关闭窗口后继续监测，右击菜单栏图标可以退出。

## 只限制微信，保留其他应用原有审批

1. 点击菜单栏图标，选择微信。点“选择本机微信…”核对客户端的 Bundle ID。预设 `com.tencent.xinWeChat` 只是示例。不同渠道或版本可能有不同标识，若不一致，核对将被替换的内容后再保存。
2. 在“应用”里把微信设成“拒绝访问”。观察对象只用于本机提醒。按需要把实际观察到的控制端 ID 设为“仅观察”。宿主进程出现无法证明控制端正在工作，系统也可能不列出某些后台助手。
3. 打开“配置”，保持严格模式关闭。点“核对配置文件…”，选择当前客户端使用的 `$CODEX_HOME/config.toml`。默认路径是 `~/.codex/config.toml`，可在文件面板按 ⇧⌘G 前往。助手只读所选普通文件，限制 1 MiB，不接受最终路径是符号链接的文件。
4. 备份个人配置。普通模式下，如果试合并通过，“复制缺失项”会按文件现状提供完整表或仅缺少的键。按照界面提示将内容放到文件末尾或已有表内。没有配置文件时可复制完整片段手动创建。出现相反规则时请逐项核对，避免重复定义。复制会把应用 ID 写入系统剪贴板，可能同步到其他设备。
5. 保存后重新选择文件核对，并重新启动客户端。看到所选文件匹配仍需验证规则是否生效。请先用两个[合成测试应用](Docs/Validation.md)分别验证 Computer Use、Skydive 文字和语音模式，保留正反对照结果。

严格模式额外拒绝未列出的应用，需要至少一个“允许例外”。允许项仍受常规审批和其他策略约束。该模式会影响其他应用，仅在有此需求时启用。

## 菜单栏操作

| 操作 | 结果 |
|---|---|
| 左击状态图标 | 查看当前应用、运行状态、配置核对结果和共存时长。点应用可定位到规则或预填候选标识 |
| 点击眼睛 | 隐去面板中的应用名称、标识符和图标，避免点行跳转。管理窗口和导出仍显示真实规则 |
| 右击或按住 Control 点击 | 管理应用、查看记录、切换仅图标显示或退出 |
| 点提示音 | 开启、关闭或静音 15、30、60 分钟。静音时仍监测，恢复后只在新风险出现时提示 |
| ⌘1 到 ⌘4 | 在管理窗口中切换应用、配置、记录、通用 |
| ⌘F、⌘N、⌘E | 搜索、添加或编辑所选应用。移除本地规则后可撤销 |
| 通用 | 选择登录时启动、隐藏名称、简短状态和液态玻璃。系统要求审批时需在登录项设置中确认 |

## 只读核对规则

[普通模式示例](Examples/wechat.toml)只拒绝示例微信 ID。[双窗口测试示例](Examples/canaries.toml)会限制其他应用，只适用于短时受控测试。选择一种合适的片段，避免直接拼接同名表。

可选命令需要 Python 3.11 或更新版本。第一条检查示例文件，第二条在手动合并后比对个人配置。请把第一个文件参数换成自己导出的片段。脚本只读这两个指定文件，不上传、不输出无关配置值。

```sh
python3 Scripts/verify_policy.py Examples/wechat.toml
python3 Scripts/verify_policy.py Examples/wechat.toml --config "${CODEX_HOME:-$HOME/.codex}/config.toml"
```

返回码 0 表示指定检查通过，1 表示规则不符，2 表示文件或格式错误。它不解析项目配置层和组织要求，也不能证明产品执行结果。

## 在 Mac 构建

需要 Apple Silicon、macOS 26、含 macOS 26 SDK 的 Xcode 26 及命令行工具。首次构建需获取 [TOMLDecoder 0.4.5](https://github.com/dduan/TOMLDecoder/tree/0.4.5)，版本和提交由 Package.resolved 固定。[许可证](Docs/TOMLDecoder-LICENSE.md)随应用分发。以下命令从源码目录开始运行。

```sh
swift test --disable-swift-testing
Scripts/build-macos.sh
open Artifacts/ApplicationIsolationManager/IsolationMenu.app
```

也可用 Xcode 打开 `Package.swift` 阅读和调试。登录项、LSUIElement 和沙盒以打包后的应用为准。输出还包括 `AIM Target.app` 和 `AIM Control.app` 两个独立的测试应用，正常使用无须启动。构建脚本仅签署本项目产物，默认临时签名（ad hoc）。如需稳定签名可设置 `SIGN_IDENTITY` 为自己钥匙串中的签名身份。分发还需要 Developer ID 签名和公证。来自 CI 的构建未公证，若系统阻止打开，请在本机从源码构建。无需改变 Gatekeeper、SIP 或启动安全性。

## 权限与实现

- `IsolationCore` 负责规则校验、确定性 TOML 输出、共存判断和内存日志。Linux 也可用 Swift 6 运行核心测试。
- `IsolationMenu` 使用 SwiftUI、NSWorkspace 与 SMAppService。应用沙盒仅额外允许访问用户选择的文件。核对时仅在内存中解析所选文件。不会把路径、原文或无关值写进日志。用户主动导出时，通过保存面板新建片段或筛选后的事件文件。规则和界面偏好保存在本地。内存日志最多 100 条，只含事件和时间，退出清空。
- `AccessCanary` 提供仅像素、仅辅助功能标记、点击计数和无发送功能的输入框。每轮使用随机测试值。
- 管理器不请求屏幕录制、辅助功能、输入监控、自动化、麦克风或完全磁盘访问权限。无录制、注入、进程隐藏、键盘钩子、强制退出第三方应用或联网功能。

卸载前先在偏好设置关闭登录自启。删除本项目应用不会撤回手动合并的规则，需要在原配置中单独恢复。
