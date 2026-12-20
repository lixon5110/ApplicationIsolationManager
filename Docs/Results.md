# 0.2.0 实测记录

**测试对象是管理器和合成应用。没有登录真实微信或启动 Skydive。** 以下证据不能证明第三方应用看不到彼此，也不能证明 Skydive 的屏幕、辅助功能或输入路径已阻断。

## 测试环境

[2026-12-20 界面与功能验证](https://github.com/lixon5110/ApplicationIsolationManager/actions/runs/50614764877) 使用[应用代码 3f6245d](https://github.com/lixon5110/ApplicationIsolationManager/commit/3f6245d416ae49ddc371f88d63adb70e92498c7d)。GitHub 托管 macos-26 arm64，系统 26.7.3（25G342），Xcode 26.6，Apple Swift 6.3.3。此次通过 48 项 Swift 测试与 8 项 Python 测试。之后新增 1 项排序复测，当前套件包含 49 项 Swift 测试。可在[主分支构建记录](https://github.com/lixon5110/ApplicationIsolationManager/actions/workflows/macos.yml?query=branch%3Amain)逐次查看结果。

## 检查项目

| 组别 | 当前用例数 | 观测范围 |
|---|---:|---|
| PolicyTests | 9 | 默认拒绝项、标识符字符、角色冲突、排序、归档恢复和版本校验 |
| MonitorTests | 7 | ID 与名称匹配、并发与前台、实例计数、日志容量、告警去重 |
| ExportTests | 4 | 导出与示例逐字一致。拒绝保留文件名、已存在文件和符号链接 |
| SessionTests | 9 | 共存计时与轮次、时钟和静音、角色优先级、多实例、日志过滤、前台优先排序、无名称应用 |
| ConfigurationTests | 7 | 本机 TOML 解析和只读核对、误匹配、默认范围、符号链接、最大文件大小、缺项试合并和冲突拒绝 |
| DesktopTests | 3 | 独立偏好域和损坏恢复。实际启动两个测试应用，观察 NSWorkspace 更新，不手动刷新 |
| MenuTests | 5 | 真实状态栏图标和弹窗、隐藏名称、定时静音、系统显示偏好、工具栏、快捷菜单、编辑时重入、窗口激活策略 |
| InteractionTests | 4 | 定位应用、保留草稿、遮挡后不带出原始 ID、撤销、文件核对与修改后清除旧结果 |
| RenderingTests | 1 | 生成浅色、深色、实色回退、遮挡、长名单、重复输入、最小窗口和核对状态等多个视图，断言渲染尺寸 |
| Python 标准库测试 | 8 | 文件比较、错误码、非法配置和不回显无关值。原文件保持不变 |

在 Linux x86_64 的 Swift 6.1.3 上复测 36 项跨平台核心用例，全部通过。与 macOS 套件中的同一批用例不重复计数。LLVM 统计 IsolationCore 四个源文件覆盖 379 / 382 个可执行代码行，覆盖率 99.21%。这不包含 macOS 界面、第三方依赖或厂商行为。

用 Draft 7 校验器对照 [OpenAI 官方 schema](https://learn.chatgpt.com/docs/config-schema.json) 核对两个 Examples 文件，二者均符合格式。把其中一个决定换成非法字符串会被拒绝。该验证只说明文件格式。

## 打包与窗口

- 三个应用通过 arm64 架构、Info.plist 和代码签名检查。签名中管理器只有应用沙盒与用户所选文件读写权限，两个测试应用只有沙盒。三进程能同时启动并短时保持运行。
- 直接从测试进程创建 NSStatusItem，待机时弹窗内容为 344 × 270 点。切换到合成共存状态后，面板增高，状态文字随之改变。关闭管理窗口后再次打开使用同一窗口。添加规则时再次触发页面跳转能保留编辑表单。
- 启动打包后的管理器，并以 `--settings` 再次启动。两次都用 NSRunningApplication 按本次进程 ID 读到 `.accessory`。这是系统不显示 Dock 图标的激活策略。演示程序保留普通 Dock 行为。
- 另用 Launch Services 启动独立的测试宿主，验证窗口可以成为主键盘窗口、实际可见、工具栏与页面一致、激活策略保持为 accessory。托管桌面没有授予前台焦点，不能据此确认用户键盘输入体验。
- 托管系统开启了降低透明度和减少动态效果。测试覆盖自定义玻璃分支、实色回退和八种显示偏好组合。系统合成仍服从运行器设置，未在本地普通透明度桌面确认折射、动画或壁纸透色。测试图仅来自测试进程自己的合成窗口。

[待机](Images/idle.png) · [共存](Images/panel.png) · [遮挡名称](Images/private.png) · [应用](Images/rules.png) · [深色](Images/rules-dark.png) · [编辑](Images/editor.png) · [缺项核对](Images/audit.png)

## 仍需真机验收

按[验收矩阵](Validation.md)分别检查微信登录、更新及版本兼容性，核对真实 helper 身份，验证文字与语音、屏幕、AX 与键鼠路径。还需测试登录项登记与注销重登、旁白和键盘导航、实际玻璃外观、睡眠、多屏和空间切换。实际权限与规则解释取决于安装版本、授权主体和组织策略。

产物为临时签名，未使用 Developer ID 或 Apple 公证。签名完整性检查无法保证 Gatekeeper 放行。需要严格保密时，请先结束控制会话和共享，必要时在系统设置撤销对应权限。
