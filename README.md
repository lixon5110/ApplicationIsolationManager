# Skydive 微信守护 · Skydive Guard for WeChat

[English](README.en.md)　·　[下载与常见问题](https://skydive-wechat-guard.wlx5110.chatgpt.site/)　·　[Windows 使用说明](https://github.com/lixon5110/ApplicationIsolationManager/blob/main/Windows/README.md)　·　[macOS 使用说明](#macos)　·　[全部版本](https://github.com/lixon5110/ApplicationIsolationManager/releases)

微信和独立的 Skydive 同时运行时，工具会弹出 **“Skydive，请勿操作微信”**。可以只看状态、接收提醒，或授权工具请求 Skydive 正常退出。还可以为微信生成 Computer Use 拒绝规则，核对自己选择的配置文件。

| 系统 | 直接下载 | 怎么选 |
|---|---|---|
| **Windows 11 / 10** · 0.4.0 | **[安装版 EXE](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-Windows-Setup.exe)**　·　[免安装 ZIP](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-Windows.zip) | 同一个托盘应用包含三种模式，默认弹窗 |
| **macOS 26** · Apple Silicon · 0.4.0 | **[自动退出版 DMG](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-AutoQuit-arm64.dmg)**　·　[ZIP](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-AutoQuit-arm64.zip) | 需要自动退出时选这个版本。使用当前用户权限，在 App Sandbox 外运行 |
| **macOS 26** · Apple Silicon · 0.4.0 | **[沙盒标准版 DMG](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-arm64.dmg)**　·　[ZIP](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-arm64.zip) | 只需提醒、查看状态和核对规则时选这个版本 |

[八个下载文件的 SHA-256](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SHA256SUMS.txt)　·　[双平台完整源码](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-Source.zip)　·　[macOS 测试包](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-TestKit-arm64.zip)

> [!IMPORTANT]
> **弹窗只提醒本机用户。** 工具不能强制拦截读屏、界面元素读取或模拟输入，也不能隐藏进程或保证微信不检测到 Skydive。Computer Use 规则只在支持并执行它的客户端生效。打开私人聊天前，请先结束控制和共享。在 Skydive 输入框外，1 秒内按两次 Esc 可停止当前操作，语音和共享需另行确认。

项目独立开发，与 OpenAI、腾讯和微软无隶属关系。下载请选表中对应系统的文件。也可以打开[最新发行页](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest)，在 **Assets** 中按文件名下载。GitHub 的 `Source code` 只包含源码。

## 如何降低 Skydive 误操作微信或微信退出登录的风险？

1. **先停操作，再打开私聊。** 点 Stop 或在 1 秒内连按两次 Esc。Windows 请在 Skydive 输入框外操作。Mac 点波形结束语音，Windows 点 Stop 停止监听，再确认共享已经结束。单纯移动鼠标可能只会暂时接管。[Skydive 官方操作说明](https://learn.chatgpt.com/docs/features/skydive#interrupt-and-steer)
2. 在 **ChatGPT → 设置 → Computer Use** 的 **Always-allowed apps** 中移除微信，拒绝新的微信授权请求。Mac 还需检查 **Locked use**，锁屏不能证明控制已停止。其他应用的审批可以保留。[Computer Use 授权说明](https://learn.chatgpt.com/docs/computer-use#permissions-and-approvals)
3. 在支持该规则的客户端中，为本机核实过的微信标识设置 `deny`，保留其他应用原有的审批路径。Mac 用[测试包中的两个窗口](Docs/Validation.md)，Windows 用[两个无敏感数据的测试应用（W5）](https://github.com/lixon5110/ApplicationIsolationManager/blob/v0.4.0/Windows/BOUNDARIES.md#真机验收)先做对照。文件核对一致不能证明 Skydive 的语音、视频和其他所有访问路径都执行了规则。

守护工具不会读取聊天记录或修改微信。它无法判断账号为何退出登录，也不能保证微信永不掉线或让运行中的程序不可见。

## Windows

1. 推荐使用 Windows 11。最低要求为 Windows 10 版本 2004（19041）。运行安装程序，或将 ZIP **全部解压**后打开 `SkydiveWeChatGuard\SkydiveWeChatGuard.exe`。两种方式任选其一，使用系统自带的 .NET Framework 4.8 或 4.8.1，无需管理员权限。
2. 关闭窗口会收起到系统托盘，点击图标查看两款应用的状态，右击可以退出。**守护 → 预览提醒** 无需启动微信。在“偏好设置”可启用登录启动、提示音或名称遮挡。
3. 在 **守护 → 同时运行时 → 自动退出 Skydive** 中，先选择已签名的微信主程序，再选择有独立主窗口的 Skydive，核对两者发布者后确认。请求可能中断任务。看到“退出需检查”时，仍须确认控制、语音和共享已结束。
4. 只想拒绝微信时，在 **访问规则** 中选择已签名的桌面程序，或输入商店版注册的 AUMID，选择“拒绝访问”并保持严格模式关闭。先备份，再自行合并到客户端实际使用的 `config.toml`。核对结果只反映所选文件。

**Windows 版如何解除绑定？** 在“守护”中切回“弹窗提醒”，确认“关闭并解除绑定”。安装版和免安装版共用偏好，移除应用或删除访问规则不会撤销自动退出授权。若提示保存失败，撤销只在本次运行有效。先停用 Skydive，再重新启动守护工具，检查并保存设置。

**如果托盘显示“仅宿主”**，选择“弹窗提醒”，在偏好设置开启“微信与 ChatGPT 或 Codex 同时运行时也提醒”。内置 Skydive 状态无法确认，这项提示可能误报。工具不会关闭宿主。

**Windows 安装包和应用尚未使用发行者证书签名。** SmartScreen 可能提示未知发布者。请保留系统保护，核对校验值，或按[Windows 中文指引](https://github.com/lixon5110/ApplicationIsolationManager/blob/main/Windows/README.md)自行编译。

![Windows 共存提醒，使用模拟应用数据](Docs/Images/windows-reminder.png)

<details>
<summary>查看托盘、守护模式与规则核对界面</summary>

![托盘面板](Docs/Images/windows-tray.png)
![三种处理方式](Docs/Images/windows-overview.png)
![仅宿主时的提示](Docs/Images/windows-host.png)
![配置与拒绝规则冲突](Docs/Images/windows-rules.png)

以上是原生 WPF 界面，使用测试数据与实色侧栏。[Windows 测试结果](Docs/Windows-Results.md) · [技术边界与双客户端验收](https://github.com/lixon5110/ApplicationIsolationManager/blob/v0.4.0/Windows/BOUNDARIES.md)

</details>

## macOS

**需要自动退出时请选 AutoQuit 版。** 只想收到提醒、核对配置，请选沙盒标准版。两版默认都只弹窗，选一个安装即可。工具常驻菜单栏，管理窗口打开时也不会出现在 Dock。

1. 确认“关于本机”显示 Apple 芯片和 macOS 26。当前包不支持 Intel Mac。
2. 打开 DMG，把其中的 `SkydiveWeChatGuard-AutoQuit.app` 或 `SkydiveWeChatGuard.app` 拖到 `Applications`，推出磁盘映像。如果下载的是 ZIP，解压后把同名应用移到“应用程序”。
3. 从“应用程序”启动，查看屏幕右上角。若图标被刘海或其他项目遮住，再次打开应用即可显示管理窗口。关闭窗口会继续监测，右击图标可以退出。
4. 界面跟随 macOS。可在“系统设置 → 通用 → 语言与地区 → 应用程序”选择简体中文或英文，重新启动应用。

**签名说明**　发布包使用临时签名，未经 Apple Developer ID 签名与公证，Gatekeeper 可能阻止打开。遇到此情况请审阅源码并按下方步骤在本机编译。无需关闭 Gatekeeper、SIP 或修改启动安全性。

<details>
<summary>可选，校验已下载的文件</summary>

在“终端”运行下列命令，把输出的 64 位十六进制摘要与[同一版本](https://github.com/lixon5110/ApplicationIsolationManager/releases/tag/v0.4.0)的 `SHA256SUMS.txt` 中同名文件一行逐字比较。使用 ZIP 时把文件名换成实际下载的名字。若不一致，请停止安装并重新下载。校验和只用于检查文件完整性。

```sh
shasum -a 256 ~/Downloads/SkydiveWeChatGuard-arm64.dmg
```

</details>

### 微信和 Skydive 同时运行时

点菜单栏图标 → **同时运行时**，也可以打开“通用 → 微信与 Skydive”。点“预览提醒”可在不打开任一应用时测试弹窗。

| 模式 | 触发后的行为 |
|---|---|
| 仅查看 | 只更新状态。提示音有独立开关 |
| **弹窗提醒，默认** | 先开微信或先开 Skydive 都会提醒。新控制端或 Helper 出现时会再次提醒。点“复制指令”后可自行发给 Skydive，工具不代发，弹窗本身不会约束控制端 |
| **自动退出 Skydive** | 仅 AutoQuit 版可选。请求绑定的应用正常退出，可能中断任务。身份不明、请求失败或 5 秒后仍可见时改为弹窗 |

![真实弹窗使用合成应用数据](Docs/Images/reminder.png)

在菜单栏点 **打开微信前检查**，可查看当前运行迹象、本地规则、上次配置核对和人工停止步骤。检查页不会启动外部应用。进入 **通用 → 防止误操作**，可单独启用“仅发现宿主时也提醒”或“微信回到前台时再次提醒”，后者至少间隔 15 秒。两项默认关闭。

<details>
<summary>查看检查页、通用设置及仅宿主提醒</summary>

![打开前检查发现示例配置冲突](Docs/Images/preflight.png)
![仅宿主时提醒用户确认](Docs/Images/host.png)
![通用设置中的两个可选开关](Docs/Images/general.png)

</details>

#### 启用自动退出

1. 先退出旧版并关闭其登录项。安装文件名中带有 `AutoQuit` 的版本。两版使用独立的偏好和登录项，可用“规则备份”迁移名单。
2. 在“应用”中核对微信的 Bundle ID，保留精确的“拒绝访问”规则。然后进入“通用 → 同时运行时 → 自动退出 Skydive”。
3. 第一步选择本机微信，第二步选择你信任的独立 `Skydive.app` 或 `SkydiveHelper.app`。核对**两端**的发布者、应用标识、Team ID 和路径后确认。如果已经同时运行，确认后会立即尝试退出控制端。
   Mac App Store 分发的应用可能显示 Apple 签名。请同时核对团队 ID 和安装路径。工具会在请求前重新核对两端运行实例。发布者不明时请取消绑定。
4. 切回“弹窗提醒”或“仅查看”会清除绑定并停止新的退出请求。已发出的请求无法撤回。微信关闭后不会自动重启 Skydive。

**看到“退出需检查”时，请手动停止控制并确认共享已结束。** 关闭弹窗不会清除这条状态。点菜单栏面板的“同时运行时”可查看原因。

**从 0.3.0 升级**时，旧的单端绑定会失效，工具回到提醒模式，请重新绑定两款应用。删除对应拒绝规则或重置设置会撤销绑定，撤销删除、导入备份都不会重新授权。

只看到 Codex 或 ChatGPT 宿主不会触发这项操作。工具不关闭微信和宿主，不强制终止进程。若 Skydive 集成在宿主内部、没有独立签名应用、未被系统列出或存在多个相同实例，请使用手动停止。本次监控期间，同一进程拒绝退出或未确认退出后不重试。30 秒内重启的实例提示手动处理。唤醒或会话恢复后会重新检查。启动通知可能晚于第一帧或首个输入事件。

![自动退出版中已经启用自动退出](Docs/Images/auto-settings.png)

图中为测试身份。请以自己核实的签名信息为准，不要照抄示例标识。

<details>
<summary>查看退出失败时的状态和提示</summary>

![菜单栏保留退出需检查状态](Docs/Images/auto-failed.png)
![通用设置显示失败原因](Docs/Images/auto-check.png)

</details>

### 首次设置微信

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

### 日常使用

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

### 本机数据与卸载

- 沙盒标准版只有应用沙盒和用户所选文件读写权限。[Apple 的正常退出 API](https://developer.apple.com/documentation/appkit/nsrunningapplication/terminate()) 不允许沙盒应用退出其他应用，因此自动退出版在沙盒外运行，没有特权辅助进程。两版均不要求管理员权限、辅助功能、录屏、输入监控、麦克风或完全磁盘访问。无需降低系统安全等级。
- 两版均不上传信息。自动退出绑定仅在该版的本机偏好中保存两端的应用标识、可执行文件名、签名团队 ID 和安装路径，不进入规则备份或事件日志。自动退出版另有一个空的本地锁文件，用于避免多个副本重复发出退出请求。
- 只读核对后最多 10 分钟监听该文件的变更通知。不会自动重读、改写文件或保存路径。规则和偏好留在本机，记录最多 100 条，只含时间与事件，退出清空。
- 规则备份包含 Bundle ID、类别和严格模式，不含配置原文、日志、自启或声音设置。请妥善保管。手动导出的记录和备份需要自行删除。
- **卸载或换用标准版前**，请在自动退出版选择“通用 → 同时运行时 → 弹窗提醒”或“仅查看”来解除绑定。移除应用后，偏好设置可能保留。若绑定仍在，重新安装并启动自动退出版时，一旦两端同时运行并通过核验，它可能立即请求 Skydive 退出。
- 卸载时关闭登录自启，退出并移除应用。更新时先退出旧版，再把新应用放回原位置。如需撤回手动合并的规则，请恢复自己的配置备份并重启客户端。

### 从源码构建

在 Apple Silicon Mac 上安装含 macOS 26 SDK 的 Xcode 26、命令行工具和 Python 3。下载并解压[源码包](https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/SkydiveWeChatGuard-Source.zip)，在源码目录运行。首次编译需要联网下载由 `Package.resolved` 锁定的 [TOMLDecoder 0.4.5](https://github.com/dduan/TOMLDecoder/tree/0.4.5)，[依赖许可证](Docs/TOMLDecoder-LICENSE.md)随包分发。

```sh
cd ~/Downloads/ApplicationIsolationManager
swift test --disable-swift-testing
Scripts/build-macos.sh
open Artifacts/ApplicationIsolationManager/SkydiveWeChatGuard.app
```

上面打开的是标准版。需要自动退出时，仅启动 `Artifacts/SkydiveWeChatGuard-AutoQuit.app`。可选执行 `Scripts/make-dmg.sh` 制作两个 DMG。构建默认临时签名，`SIGN_IDENTITY` 可指定钥匙串中的签名身份。对外正式分发还需要 Developer ID 和公证。

可用 Python 3.11 或更新版本检查导出的片段。请把示例路径改为实际导出的文件。退出码 0 表示检查通过，1 表示规则不符，2 表示读取或格式错误。

```sh
python3 Scripts/verify_policy.py Examples/wechat.toml
python3 Scripts/verify_policy.py Examples/wechat.toml --config "${CODEX_HOME:-$HOME/.codex}/config.toml"
```

[隔离边界与官方依据](Docs/Feasibility.md) · [交互设计](Docs/Design.md) · [测试结果](Docs/Results.md) · [验收矩阵](Docs/Validation.md) · [OpenAI Computer Use](https://learn.chatgpt.com/docs/computer-use) · [Skydive](https://learn.chatgpt.com/docs/features/skydive)
