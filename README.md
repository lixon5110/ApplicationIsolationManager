# 应用隔离助手 · Application Isolation Manager

**[下载 macOS 安装包（DMG）](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/AIM-Menu-arm64.dmg)**　·　[English guide](README.en.md)　·　[全部版本](https://github.com/lixon5110/ApplicationIsolationManager/releases)

macOS 26 · Apple Silicon · 0.3.0 · 简体中文 / English

在菜单栏查看微信和 Skydive 是否同时运行，生成针对微信的 Computer Use 拒绝规则，逐项检查自己的 `config.toml`。应用默认只在菜单栏显示，打开设置也不会占用 Dock。

**[Download for Mac](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/AIM-Menu-arm64.dmg)** · [Installation and setup in English](README.en.md). Monitor app activity and review Computer Use rules. AIM cannot enforce screen or input isolation against Skydive.

> [!IMPORTANT]
> **助手无法强制阻止 Skydive 读屏、读取辅助功能元素或向微信输入，也不能让微信检测不到它。** 规则只对支持并执行该策略的 Computer Use 客户端有意义。打开敏感聊天前，请先结束控制和共享。在 Skydive 中，1 秒内按两次 Esc 可停止当前操作，语音和屏幕共享需另行确认已停止。

## 下载安装

日常使用只需下载 **DMG**。如果已经下载 ZIP，就不用再下载 DMG。

| 用途 | 直接下载 | 里面有什么 |
|---|---|---|
| **安装应用，推荐** | [AIM-Menu-arm64.dmg](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/AIM-Menu-arm64.dmg) | 主程序和“应用程序”快捷方式 |
| 直接解压 | [AIM-Menu-arm64.zip](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/AIM-Menu-arm64.zip) | 同一份 `IsolationMenu.app` |
| 验证控制端行为 | [AIM-macOS-arm64.zip](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/AIM-macOS-arm64.zip) | 主程序、两个测试窗口、中英文说明、示例和核对脚本 |
| 自行编译 | [AIM-Source.zip](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/AIM-Source.zip) | 完整源码、测试和构建脚本 |
| 检查下载完整性 | [AIM-SHA256.txt](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/AIM-SHA256.txt) | 上述四个文件的 SHA-256 摘要 |

1. 确认“关于本机”显示 Apple 芯片和 macOS 26。当前包不支持 Intel Mac。
2. 打开 DMG，把 `IsolationMenu.app` 拖到 `Applications`，推出磁盘映像。如果下载的是 ZIP，解压后把同名应用移到“应用程序”。
3. 从“应用程序”启动，查看屏幕右上角。若图标被刘海或其他项目遮住，再次打开应用即可显示管理窗口。关闭窗口会继续监测，右击图标可以退出。
4. 界面跟随 macOS。可在“系统设置 → 通用 → 语言与地区 → 应用程序”选择简体中文或英文，重新启动应用。

**签名说明**　发布包使用临时签名，未经 Apple Developer ID 签名与公证，Gatekeeper 可能阻止打开。遇到此情况请审阅源码并按下方步骤在本机编译。无需关闭 Gatekeeper、SIP 或修改启动安全性。

**找不到下载文件时**　打开[最新发行页](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest)，展开 **Assets**，选择对应文件名。GitHub 自动生成的 `Source code` 只含源码。若返回 404，先确认仓库已公开，或使用拥有访问权限的账号登录 GitHub。

<details>
<summary>可选，校验已下载的文件</summary>

在“终端”运行下列命令，把输出的 64 位十六进制摘要与[同一版本](https://github.com/lixon5110/ApplicationIsolationManager/releases/tag/v0.3.0)的 `AIM-SHA256.txt` 中同名文件一行逐字比较。使用 ZIP 时把文件名换成实际下载的名字。若不一致，请停止安装并重新下载。校验和只用于检查文件完整性。

```sh
shasum -a 256 ~/Downloads/AIM-Menu-arm64.dmg
```

</details>

## 首次设置微信

![菜单栏显示微信和控制端候选同时运行，使用合成数据](Docs/Images/panel.png)

1. **核对本机应用。** 点菜单栏图标 → 微信 → “选择本机微信…”，选择实际安装的微信。预设 `com.tencent.xinWeChat` 只是示例。若 ID 不同，先核实安装来源和大小写，再确认替换。无需启动或修改微信。
2. **保留其他应用原有审批。** 在“应用”页将微信设为“拒绝访问”，在“配置”页保持“严格模式”关闭。“仅观察”用于识别本机控制端，不写入 Computer Use 配置。仅发现 Codex 或 ChatGPT 宿主，无法确认 Skydive 正在操作。
3. **只读检查。** 点“核对配置文件…”，选择客户端实际使用的 `$CODEX_HOME/config.toml`。默认位置是 `~/.codex/config.toml`，文件面板中可按 ⇧⌘G 前往。仅接受不超过 1 MiB 的普通文件，最终路径不能是符号链接。
4. **备份后手动合并。** 缺少拒绝项时，助手会先在内存中试合并。通过后按提示点“复制缺失项”。如果文件已有下面的表头，只合并所缺的键。如果已有相同 ID 的 `allow`，请核对后修改这一行，避免重复定义。新文件可从“配置片段”复制全部，核对时使用“逐项核对”切回结果。复制内容会进入系统剪贴板，可能同步到其他设备。
5. **重新核对并测试。** 保存后再次选择文件，确认微信行显示“文件中为 deny”。重启支持该规则的客户端，用[两个合成测试窗口](Docs/Validation.md)分别验证 Computer Use、Skydive 文字和语音。不要用真实聊天、联系人或账号数据做试验。

```toml
[computer_use.macos.bundle_ids]
"com.tencent.xinWeChat" = "deny"
```

![本地要求拒绝，所选配置却允许的示例](Docs/Images/conflict.png)

“上次核对一致”只说明所选文件在核对时包含预期规则。项目级配置、组织要求、客户端加载情况、其他工具和屏幕共享都需要单独确认。**严格模式**会额外拒绝未列出的应用，至少需要一个允许例外。允许项仍受其他审批约束。

## 日常使用

| 操作 | 说明 |
|---|---|
| 点击状态栏 | 查看运行情况、共存时长和配置摘要。点击应用可定位规则，点击“拒绝规则”打开配置 |
| 面板中的眼睛 | 隐去名称、标识符和图标。管理窗口和导出仍显示真实规则 |
| 提示音 | 开启后会在首次共存、增加目标或控制端、切换到前台目标时提醒。可静音 15、30、60 分钟 |
| 逐项核对 | 优先显示反向决定、大小写不符和缺失项。点行返回对应应用。文件变化、修改本地规则、休眠或 10 分钟到期后请重新核对 |
| 通用 → 规则备份 | 新建 JSON 备份。恢复前预览每项差异，确认影响访问范围的更改。下一次规则编辑或退出前可撤销恢复 |
| 通用 → 登录时自动启动 | 若系统要求批准，打开登录项设置确认。液态玻璃受系统降低透明度和增强对比度设置约束 |
| 右击或 Control 点击 | 快速管理应用、查看记录、仅显示图标或退出 |
| ⌘1 至 ⌘4 | 应用、配置、记录、通用。⌘F 搜索，⌘N 添加，⌘E 编辑 |

<details>
<summary>应用详情、深色模式、恢复预览</summary>

![应用详情](Docs/Images/rules.png)
![深色界面](Docs/Images/rules-dark.png)
![预览备份差异](Docs/Images/restore.png)

截图来自托管 Mac 的合成测试窗口。系统启用了降低透明度。

</details>

## 本机数据与卸载

- 主程序采用应用沙盒，只额外请求用户所选文件的读写权限。不申请辅助功能、录屏、自动化、输入监控、麦克风或完全磁盘访问，不联网。
- 只读核对后最多 10 分钟监听该文件的变更通知。不会自动重读、改写文件或保存路径。规则和偏好留在本机，记录最多 100 条，只含时间与事件，退出清空。
- 规则备份包含 Bundle ID、类别和严格模式，不含配置原文、日志、自启或声音设置。请妥善保管。手动导出的记录和备份需要自行删除。
- 更新前先退出旧版，把新应用放回原位置。卸载前关闭自启，退出并移除应用。如需撤回手动合并的规则，请恢复自己的配置备份并重启客户端。

## 从源码构建

在 Apple Silicon Mac 上安装含 macOS 26 SDK 的 Xcode 26、命令行工具和 Python 3。下载并解压[源码包](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/AIM-Source.zip)，在源码目录运行。首次编译需要联网下载由 `Package.resolved` 锁定的 [TOMLDecoder 0.4.5](https://github.com/dduan/TOMLDecoder/tree/0.4.5)，[依赖许可证](Docs/TOMLDecoder-LICENSE.md)随包分发。

```sh
cd ~/Downloads/ApplicationIsolationManager
swift test --disable-swift-testing
Scripts/build-macos.sh
open Artifacts/ApplicationIsolationManager/IsolationMenu.app
```

可选执行 `Scripts/make-dmg.sh` 制作本机 DMG。构建默认临时签名，`SIGN_IDENTITY` 可指定钥匙串中的签名身份。对外正式分发还需要 Developer ID 和公证。

可用 Python 3.11 或更新版本检查导出的片段。请把示例路径改为实际导出的文件。退出码 0 表示检查通过，1 表示规则不符，2 表示读取或格式错误。

```sh
python3 Scripts/verify_policy.py Examples/wechat.toml
python3 Scripts/verify_policy.py Examples/wechat.toml --config "${CODEX_HOME:-$HOME/.codex}/config.toml"
```

[隔离边界与官方依据](Docs/Feasibility.md) · [交互设计](Docs/Design.md) · [测试结果](Docs/Results.md) · [验收矩阵](Docs/Validation.md) · [OpenAI Computer Use](https://learn.chatgpt.com/docs/computer-use) · [Skydive](https://learn.chatgpt.com/docs/features/skydive)
