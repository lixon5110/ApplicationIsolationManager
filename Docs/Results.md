# 实测记录

**测试范围**为管理器、配置文件与自带的合成应用。测试未启动实际微信、Codex 或 Skydive。本记录不认定三条访问路径已经隔离。

应用与测试代码版本 [80c2e2e](https://github.com/wlx0413/ApplicationIsolationManager/commit/80c2e2ec31473d31f558e298f1278ff5e248b080)。[2026-12-20 的 macOS 运行记录](https://github.com/wlx0413/ApplicationIsolationManager/actions/runs/50608557750) 采用 GitHub 托管的 macos-26 arm64 运行器，系统 26.7.3（25G342），Xcode 26.6，Apple Swift 6.3.3。托管运行器只用于构建与自动测试，应用在用户 Mac 上运行不需要虚拟机。

## 已执行

| 检查 | 结果 | 观测 |
|---|---|---|
| PolicyTests | 9 通过 | 默认设置、输入字符、冲突拒绝、规则排序与存档校验 |
| MonitorTests | 7 通过 | 进程名称与精确 ID、前台、并发、实例数量、日志容量与告警去重 |
| ExportTests | 4 通过 | 导出与示例逐字匹配，拒绝保留文件名、覆盖与已有符号链接 |
| DesktopTests | 3 通过 | 隔离的偏好设置域、异常恢复、真实应用启动和退出。未手动刷新，AppKit 通知使目标与观察计数随两个测试应用的启动和退出而改变 |
| RenderingTests | 1 通过 | 在测试进程中生成菜单面板和四个设置页的原生视图，检查实际尺寸和渲染结果 |
| Python 标准库 TOML 文件测试 | 8 通过 | 成功、错误状态码，不一致规则与非法配置，不改动输入且避免回显测试秘密值 |
| Release 构建与启动 | 通过 | 三个应用均为 arm64，Info.plist 及代码签名通过校验。读回沙盒 entitlement，三个进程并发启动并短时保持运行 |
| Linux 核心复测 | 20 通过 | Debian x86_64 的 Swift 6.1.3，复测上述前三组，共享同一批用例，不重复计数 |

macOS 共运行 **24 项 Swift 测试和 8 项 Python 测试**。另在本地用 Draft 7 校验器对照 [OpenAI 官方 schema](https://learn.chatgpt.com/docs/config-schema.json)，两个 Examples 文件均符合格式，添加一条含无效字符串的规则后会被拒绝。这是格式验证，不能推断本机客户端实际采用了配置。

对返回的面板和四个设置页做了人工查看。测试使用独立数据，窗口内容区为 660 × 554 点。测试宿主并非安装后的主程序，偏好页可能显示服务不可用。登录项注册不在这些用例中。界面示例见[菜单面板](Images/panel.png)和[应用名单](Images/rules.png)。

## 未验证的行为

- 没有登录任何微信或 OpenAI 账号，未测试真实微信登录、更新、共存冲突、特定版本 helper 的可见性和签名身份。
- 未打开真实屏幕共享，未授予辅助功能、输入监控或录屏权限。没有测试 Skydive 文字、语音与 Computer Use 对目标应用的实际读取和动作结果。
- 未在安装后注册登录项、批准服务、注销重登，未模拟系统升级、休眠、跨显示器和 Spaces 下的全部场景。
- 产物使用临时签名，没有 Developer ID 和 Apple 公证。通过 codesign 检查只能说明构建时签名与内容匹配，不能保证下载后 Gatekeeper 自动放行。

参照[验收矩阵](Validation.md)逐项记录。若需要真正保证画面、AX 树和输入全部被阻断，在厂商明确提供并验证这种边界前，不应用此原型承载该安全承诺。
