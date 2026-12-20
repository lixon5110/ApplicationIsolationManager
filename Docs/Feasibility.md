# 同一桌面下微信和 Skydive 的隔离边界

## 技术判断

在 macOS 26 的同一登录会话中，两个原生应用通常可以并发运行。若某一版本会在发现另一款应用后拒绝启动、登录或继续运行，管理器无法保证兼容。首先用测试账号在没有管理器时复现，记录版本、启动顺序和公开错误提示。发生拒绝时停止测试并联系厂商，不改变进程可见性或客户端签名。

**即使双方都能运行，独立的菜单栏应用也无法用受支持的公开接口，强制禁止已经获授权的 Skydive 单独读取或操作微信，同时保留其对其他应用的完整能力。** 这个结论针对第三方、同会话、同桌面、无需修改任一客户端的约束。它不排除控制端自己在捕获和动作执行前实施目标限制。

有硬性保密要求时，在显示真消息前结束 Skydive 会话并核实屏幕共享已停止，必要时在“系统设置 → 隐私与安全性”关闭相关主体的录屏、辅助功能等授权并按系统提示重启。这样会同时影响对应主体对其他应用的能力。如果不能接受该影响，则在厂商明确支持并验证相应隔离前，建议不要在敏感桌面使用该功能。

## 按访问路径分解

| 层面 | 公开机制的实际粒度 | 独立管理器能做的事 | 不能承诺的事 |
|---|---|---|---|
| 进程与文件 | 进程有独立地址空间。App Sandbox 用签名和 entitlement 限制受沙盒约束的主体，部分文件另受 TCC 保护 [1] | 标准版把管理器放入沙盒，限制文件和网络能力。可选自动退出版运行于沙盒外 | 不能给已安装的第三方进程追加沙盒、创建私有 WindowServer 或约束其所有同用户数据路径 |
| TCC | 对录屏、辅助功能、输入监控等服务按请求方或责任主体授权。父应用与 helper 的实际归属要核对，不能由进程名推断 [2][3] | 指引用户核对系统设置。受管设备可由管理员部署合适的 PPPC | 不能用授权 API 读取或无提示切换别人的完整 TCC 状态，不能为这些服务配置来源到目标的排除矩阵 |
| 屏幕 | ScreenCaptureKit 的 SCContentFilter 约束使用它的流或截图请求。分享选择器的 excludedBundleIDs 影响该选择器的可选对象 [4][5] | 若控制捕获方，优先选定授权窗口，或按显示器排除完整应用集合 | 无法将过滤器插到别人的流中。窗口置后、最小化、移到另一 Space、遮罩均不构成边界。Apple 明确不应依赖 NSWindow.SharingType.none 防捕获 [6] |
| 辅助功能 | AXIsProcessTrusted 查询调用者。AXUIElementCreateApplication 可按 PID 建立目标引用，属性读写和动作还受可访问性实现等约束 [3] | 自有自动化工具可在枚举、读取、执行前检查目标 | 没有第三方逐次否决其他 AX 客户端访问指定 PID 的公开机制。即使像素完全过滤，AX 仍须单独治理 |
| 输入和自动化 | CGEvent 支持事件流和定向投递。部分 event tap 能丢弃所见事件，但会受权限、位置、时序和超时影响 [7] | 自有控制端按实际命中窗口、焦点和目标身份复核。协调器可提示用户停止操作 | 前台 PID 不代表事件最终接收方。AX 动作、直接设置值、Apple Events 也不要求走同一个 tap。输入监控权本身不等于阻断权 |
| 生命周期 | NSWorkspace.runningApplications 是可观察的应用集合。普通启动通知会漏掉后台和 LSUIElement 应用 [8] | 启动快照、KVO、激活及唤醒时更新，发现共存就提示 | XPC 服务和无界面 helper 可能不可见。观察到进程不证明在采集，观察不到也不证明已停止。通知可能晚于第一帧或第一条事件 |

[2] 中 Apple Events 的 PPPC 可指定接收方，这是特定通道的例外。它不覆盖 AX、录屏和所有键鼠事件。即便具备设备管理权限，PPPC 的 Screen Recording、Accessibility、Post Event 也不能拼成这里需要的跨应用防火墙。Endpoint Security 的部分文件及进程事件同样不能充当 WindowServer、AX 和输入的统一授权点。管理器不读取 TCC 数据库，不使用 tccutil 做焦点切换，不请求系统扩展或管理员权限。

## OpenAI 的两个验证对象

1. **Computer Use**。公开[配置参考][10]、[用户配置 schema][11]与[受管配置][12]记录了按精确 macOS Bundle ID 控制原生应用的规则。个人配置通常位于 `$CODEX_HOME/config.toml`（默认 `~/.codex/config.toml`）。受管要求由管理员通过管理控制台或受支持的 requirements.toml 等途径配置。任一策略来源的拒绝仍然有效。`allow` 只允许继续经过其他策略和审批。删除“始终允许”只能取消持久批准，不能替代拒绝规则。[13]
2. **Skydive / SkydiveHelper**。[Skydive 文档][14] 描述了语音时实时屏幕视频、麦克风、鼠标和键盘操作，列出快捷键、自定义指令等选项。所查公开文档没有承诺 Skydive 全程使用 Computer Use 的 bundle_ids 规则，也未确认独立的按应用排除接口。旧版本或名为 SkydiveHelper 的可执行文件与当前产品之间的映射同样需核实。自定义指令不能保证内容在传给模型前已过滤。不能靠模型回答“没看到”来证明没有传输数据。

先核实当前安装版本、实际 TCC 责任主体和本机 ID。示例仅说明语法，微信不同发行渠道、扩展、通知进程及网页版不一定共用 ID。按实际安装路径替换下列参数，读取无需启动应用。

```sh
/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' '/Applications/WeChat.app/Contents/Info.plist'
codesign -dv --verbose=4 '/Applications/WeChat.app' 2>&1 | grep -E 'Identifier=|TeamIdentifier='
```

尽量保留其他应用现有行为时，省略全局默认项，仅配置拒绝。保持引号，避免 TOML 把点号解释成层级。

```toml
[computer_use.macos.bundle_ids]
"com.tencent.xinWeChat" = "deny"
```

若希望将 Computer Use 限制到极少数已核实的应用，可用下方更严格的独立方案。此时未列出的原生应用也会被拒绝，影响兼容性。两段不要叠加。已有同名表时合并对应键，避免重复定义。不要把只在受管要求中出现的键复制到个人配置中。

```toml
[computer_use]
default_app_access = "deny"

[computer_use.macos.bundle_ids]
"com.tencent.xinWeChat" = "deny"
"com.apple.calculator" = "allow"
```

同一个主体还可能通过终端、文件、工具、浏览器、通知、输入法、剪贴板或其他获准应用内嵌的内容接触信息。关闭通知预览，避免复制敏感信息，单独审计文件可读范围、浏览器登录和连接器。产品策略不能阻止同用户下能改写用户配置的进程，也不会删除已采集的信息。

## 架构与实施难度

| 模块 | 实现选择与边界 | 难度 |
|---|---|---|
| 本地菜单栏 | NSStatusItem 和 NSPopover 承载 SwiftUI，主线程收取 NSWorkspace 快照。AppKit 管理独立设置窗口，规则与观察分开，避免读取聊天内容 | 低至中，需覆盖切换、休眠、多实例、宿主改名 |
| 规则核心 | Swift 值类型校验精确 ID、冲突、默认行为，生成确定性 TOML。观察对象与拒绝目标分开 | 低，配置兼容性需逐版本核实 |
| 配置核对 | 用户通过 NSOpenPanel 选择 config.toml。只读打开普通文件，在后台解析顶层 Computer Use 决定。仅保留预期规则的逐项结果和核对时间，变更或超时清空 | 中。不能探测真实加载路径、组织政策、客户端缓存和 Skydive 执行结果 |
| 登录与诊断 | SMAppService.mainApp，显式开关、审批状态、有限内存事件记录 [9] | 中，需验证签名、安装位置和系统审批 |
| 原生策略联动 | 用户审阅后合并到支持该语法的 Computer Use 版本，或由组织管理员部署并测试 | 中，受产品版本和管控策略限制 |
| 受控验证 | 两份合成测试窗口分离像素、AX 与输入的正负对照。分别测 Computer Use、Skydive 文本及语音 | 中，黑盒只能发现泄漏，不能证明所有内部路径已封锁 |
| 强制执行 | 需要控制端供应商在传输前和执行前提供可验证的拒绝策略，或更强的系统隔离边界 | 现有限定下第三方无法完成 |

### 若能由控制端厂商实现

在创建任何屏幕流或截图前确定授权应用、窗口与进程实例，优先只包含明确允许的窗口。使用 `SCContentFilter(display:excludingApplications:exceptingWindows:)` 时不能把敏感窗口放入例外数组。新屏幕、进程重启、弹窗、身份不明或更新过滤器期间暂停输出并丢弃过渡帧。关闭不需要的音频采集。发送给模型前检查实际输出、窗口标题、AX 树、OCR、历史帧和剪贴板。

AX 检索前先校验 PID 所属应用，处理系统级焦点、菜单和代理窗口时重新校验。动作执行前核对当前进程实例、窗口、焦点和点击命中对象。遇到焦点变化、拖拽跨窗、命中不确定或全局快捷键时拒绝执行。仍需独立限制文件、终端和其他工具路径。若不能可靠绑定输入目标，就应停止该动作。该设计需要控制端配合。

## Skydive 微信守护的共存处理

**普通退出存在时间窗口。** Apple 在 [NSRunningApplication.terminate()](https://developer.apple.com/documentation/appkit/nsrunningapplication/terminate()) 的说明中明确指出，沙盒应用无法借此退出别的应用。返回 true 仅表示请求已发送，客户端可以拒绝。工具没有受支持的途径在 Skydive 首帧之前同步拦截它的启动。

- 标准版使用 App Sandbox 和用户选择文件的读写权限。发现微信与独立的 Skydive 候选同时出现后，默认用不抢键盘焦点的 NSPanel 提醒。界面允许复制指令，用户自行决定是否将其提供给 Skydive。弹窗或自定义指令无法保证控制端在采集前过滤微信。
- 可选 AutoQuit 版独立编译，使用不同的 Bundle ID 和偏好域。该程序在普通登录用户权限下运行，**未启用 App Sandbox**，拥有比标准版更大的同用户文件与网络访问能力。代码不联网、无管理员权限或后台特权组件。不会修改 SIP、TCC、启动安全性或其他应用的文件。无需自动退出时建议安装标准版。
- 用户在设置中主动选择独立应用，检查开发者及团队 ID 后确认绑定。程序核对可执行文件名、精确 Bundle ID、有效签名和 Team ID。退出前通过 [Security 框架的动态代码校验](https://developer.apple.com/documentation/security/seccodecheckvalidity(_:_:_:))，再次验证正在运行的代码是否符合所选身份。绑定信任用户核实的发布者，没有内置未经证实的 OpenAI Team ID。更新后若身份或可执行文件名改变，需要重新选择。绑定信息仅保存在该版的用户偏好中。
- 只有在微信的标识精确匹配本地拒绝规则，且只有一个实例与绑定条件相符时，才向这个实例发出正常退出请求。目标进程 ID、启动时间和可执行文件路径要一致。不会因名称匹配就退出应用。普通 Codex、ChatGPT 和其他观察对象不触发自动退出。未列在 NSWorkspace 的服务、集成在宿主内部的功能、没有独立签名应用的 helper 均无法可靠处理。
- 一次请求后 5 秒仍能看到该实例时提示用户检查。30 秒内重新出现的实例只触发提醒，避免自动重启循环。同一实例不重复请求，用户可以随时切回“弹窗提醒”或“仅查看”。进程从列表消失也不证明所有共享、语音或其他控制路径均已结束。

## 0.4.0 的双端核验与撤权

从 0.4.0 起，自动退出同时绑定微信和独立控制端。选择时按全部架构检查两个本地独立应用的签名、证书、标识、主程序与真实安装路径。请求前后两次枚举，期间对已选的两个运行实例分别做动态签名核验。只有选定的那个控制端能收到普通退出请求。启动时间、进程号、路径、团队或标识有疑义，或两个角色存在多个候选时，改为提示。用户仍须核对发布者身份，签名有效不代表开发者可信。程序只在本机偏好中保存这两组身份和路径。

移除微信拒绝项、策略无法恢复、重置设置或切回提醒都会撤销绑定。旧版的单应用授权自动失效。睡眠、屏幕休眠和会话非活动时暂停请求，三者恢复后才重新读取当前进程。以工作区事件为主，每两秒左右补查一次。本次运行中的进程拒绝或超时结果按进程号与启动时间记在内存中。冷却使用单调时钟。重新打开守护工具后会重新检查当前重叠，不能保证跨重启去重。

签名要求参考 [Apple TN3127](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements)。Mac App Store 签名与 Developer ID 证书链分别判断，始终核对代码签名信息中的团队字段。检查在后台进行，主线程在结果返回后再读取当前授权、规则和工作区。异步检查超时、撤权、暂停或实例改变都使旧结果失效。AutoQuit 使用用户目录下的空文件锁限制第二个副本，进程结束后内核自动释放锁。

[工作区的应用列表](https://developer.apple.com/documentation/appkit/nsworkspace/runningapplications)随主运行循环更新，无法将签名核对、应用枚举和普通退出合成原子操作。Launch Services 没有提供启动时间时，工具无法满足退出条件。不能据此推断控制端绝对无法在检查间隔内读屏或输入。

## 菜单栏和安全边界

“打开微信前检查”只显示当前观察、已选文件的上次核对结果和人工检查清单。它不启动微信、不发送按键，也没有“已隔离”的通过状态。请先在 Skydive 点 Stop 或在一秒内按两次 Esc，再单独结束语音和共享。检查 Computer Use 的长期审批和 Locked use。由用户决定是否继续打开微信。

打包设置 [LSUIElement][15]，进程启动和重开管理窗口都保持 [accessory][16] 激活策略。Dock 不显示管理器图标，应用仍会出现在系统管理工具中。该选择只影响本项目的界面。微信、Skydive 和其他应用继续按各自的正常方式注册和运行。管理器不隐藏进程，也不干预客户端检测。

[Liquid Glass][17] 用于操作层，常驻面板由系统弹出框承载。系统启用降低透明度或增强对比度时，应用使用实色背景。偏好设置可单独关闭自定义玻璃，系统窗口框架仍由 macOS 呈现。技术细节见[交互设计](Design.md)。

文件核对只回答“核对时所选文件是否包含预期配置”。它通过已打开的文件描述符验证类型并限制在 1 MiB 以内。检查拒绝项时使用本机 ID 的精确拼写，严格模式进一步比对默认拒绝和额外允许项。不会读取其他配置目录、上传配置信息、修改文件或重新启动控制端。即使结果一致，规则也可能尚未加载，或只覆盖部分工具。在同一文件上建立仅接收事件的描述符，不保留书签。修改、移动、替换、删除、休眠、切换会话以及 10 分钟超时都会让结果失效。事件投递有延迟，文件提供方与上层路径替换也可能影响观察，编辑后请主动再次核对。

普通模式缺少显式拒绝项时，助手只用本地 ID 在内存中试合并。若整个文件仍可解析，且所有预期决定一致，才给出粘贴位置。已有明确表头时仅复制缺失的键，无表时才建议追加表。遇到反向规则、容易混淆的大小写、重复表头或需要改变默认权限的情形，不生成插入建议。建议不会包含个人配置中的无关字段。

## 依据

- [1] [Apple · App Sandbox](https://developer.apple.com/documentation/security/app-sandbox)
- [2] [Apple · Privacy Preferences Policy Control](https://support.apple.com/guide/deployment/privacy-preferences-policy-control-payload-dep38df53c2a/web)
- [3] [Apple · AXIsProcessTrusted](https://developer.apple.com/documentation/applicationservices/1460720-axisprocesstrusted) 和 [AXUIElementCreateApplication](https://developer.apple.com/documentation/applicationservices/1459374-axuielementcreateapplication)
- [4] [Apple · SCContentFilter](https://developer.apple.com/documentation/screencapturekit/sccontentfilter) 和 [过滤器参数](https://developer.apple.com/documentation/screencapturekit/sccontentfilter/init(display:excludingapplications:exceptingwindows:))
- [5] [Apple · SCContentSharingPickerConfiguration](https://developer.apple.com/documentation/screencapturekit/sccontentsharingpickerconfiguration-swift.struct)
- [6] [Apple · NSWindow.SharingType.none](https://developer.apple.com/documentation/appkit/nswindow/sharingtype-swift.enum/none)
- [7] [Apple · CGEventTapCallBack](https://developer.apple.com/documentation/coregraphics/cgeventtapcallback)、[事件 tap 的停用](https://developer.apple.com/documentation/coregraphics/cgevent/tapenable(tap:enable:)) 和 [postToPid](https://developer.apple.com/documentation/coregraphics/cgevent/posttopid(_:))
- [8] [Apple · runningApplications](https://developer.apple.com/documentation/appkit/nsworkspace/runningapplications) 和 [应用启动通知的限制](https://developer.apple.com/documentation/appkit/nsworkspace/didlaunchapplicationnotification)
- [9] [Apple · SMAppService.mainApp](https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp)
- [10] [OpenAI · Config reference][10]
- [11] [OpenAI · config.toml JSON Schema][11]
- [12] [OpenAI · Managed configuration][12]
- [13] [OpenAI · Computer Use][13]
- [14] [OpenAI · Skydive][14]
- [15] [Apple · LSUIElement][15]
- [16] [Apple · Accessory activation policy][16]
- [17] [Apple · Liquid Glass][17]

[10]: https://learn.chatgpt.com/docs/config-file/config-reference
[11]: https://learn.chatgpt.com/docs/config-schema.json
[12]: https://learn.chatgpt.com/docs/enterprise/managed-configuration#control-browser-and-computer-use
[13]: https://learn.chatgpt.com/docs/computer-use
[14]: https://learn.chatgpt.com/docs/features/skydive

[15]: https://developer.apple.com/documentation/bundleresources/information-property-list/lsuielement
[16]: https://developer.apple.com/documentation/appkit/nsapplication/activationpolicy-swift.enum/accessory
[17]: https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views
