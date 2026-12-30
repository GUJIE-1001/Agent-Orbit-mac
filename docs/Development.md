[← 返回 Agent Island](../README.md)

# 构建与测试

## 目录

| 路径 | 用途 |
| --- | --- |
| [Sources/Controller.swift](../Sources/Controller.swift) | 面板状态、客户端切换、提醒队列与计时器 |
| [Sources/IslandView.swift](../Sources/IslandView.swift) | AppKit 绘制、外观、点击和滚动 |
| [Sources/WindowVisibility.swift](../Sources/WindowVisibility.swift) | 当前屏幕的窗口遮挡判断与刘海显隐 |
| [Sources/Model.swift](../Sources/Model.swift) | 客户端标识、额度、任务和系统内存 |
| [Sources/Codex.swift](../Sources/Codex.swift) · [Clients.swift](../Sources/Clients.swift) | 只读任务数据库、本地日志和用量读取 |
| [Sources/VisibleStatus.swift](../Sources/VisibleStatus.swift) · [GeminiUsage.swift](../Sources/GeminiUsage.swift) | 辅助功能控件识别、桌面用量解析及缓存 |
| [Sources/ChromeUsage.swift](../Sources/ChromeUsage.swift) · [UsageSchedule.swift](../Sources/UsageSchedule.swift) | 本机通信、用量校验与查询调度 |
| [Browser/](../Browser/) | Chrome Manifest V3 扩展、C 通信程序和安装脚本 |
| [Icon.swift](../Icon.swift) · [Assets/](../Assets/) | 应用图标生成和客户端图标许可 |
| [Tests/](../Tests/) | Swift、JavaScript、Python 测试 |
| [docs/images/](images/) | README 使用的示例图 |

## 主应用

所有命令均在仓库根目录运行。目标为 `arm64-apple-macosx14.0`。构建脚本调用 Apple 命令行工具中的 Swift 编译器、图标工具与本地签名工具。

```bash
bash build.sh
bash test.sh
```

- `build/Agent-Island.zip` 是签名后应用的压缩包。`build/Unsigned` 是构建中间目录。
- `build/last-signed-app.txt` 记录临时签名应用路径。重新构建会更新这个路径。
- `bash test.sh` 检查额度窗口、日期跨年、任务取消和结束去重、窗口遮挡与显隐等行为。普通测试不会向客户端发送消息。
- 当前为本地临时签名，没有做 Apple 分发公证。变更应用标识或替换签名后，应检查辅助功能授权。

## Chrome 扩展与本机通信

主应用不依赖 Node.js。要运行扩展的离线测试，另需 Python 3 和较新的 Node.js，已用 Node.js 24 验证。

```bash
bash Browser/build.sh
bash Browser/test.sh
```

这些命令构建 `build/GeminiLink`，用模拟响应检查百分比换算、重置时间、重连、退避、并发任务合并和本机通信。测试使用临时目录，无需登录 Chrome。实际安装另见 [Gemini 后台同步](Gemini.md)。

[扩展清单](../Browser/GeminiBridge/manifest.json)中的 `key` 是用于固定扩展 ID 的公开密钥。注册程序会核对 [extension-id.txt](../Browser/Native/extension-id.txt)，本机通信程序只接受匹配的扩展来源。修改标识时应一起检查清单、注册程序、扩展和测试。

<details>
<summary><strong>可选的本机验证</strong></summary>

以下操作会读取本机可用状态。使用个人账号进行验证时，请避免把日志、标题、真实额度和重置时间提交到仓库。

```bash
# 查询本机任务状态和可见窗口
bash test.sh --local

# 完成 Chrome 离线测试后，可回放已有 Gemini 任务日志
build/usage-timing --replay

# 只检查本机连接
build/link-check
```

下列两项需要先安装 Chrome 扩展，会发起真实用量查询。第一项查询一次，第二项用模拟任务触发开始、进行中和结束三次查询。两者都不会向 Gemini 发送对话。

```bash
build/link-check --read
build/live-task --read
```

</details>

## 更新效果图

首页总览使用 [overview.png](images/overview.png)，两种主题分别使用 [dashboard.png](images/dashboard.png) 和 [glass.png](images/glass.png)。其余单张图片在 [images/](images/) 中。保持文件名不变即可替换。

用本地构建生成界面检查图时，可运行以下命令。

```bash
"$(cat build/last-signed-app.txt)/Contents/MacOS/AgentIsland" --verify "$PWD/build/verification"
```

检查图在 `build/verification/` 下。它们可能包含本机的真实读数，仅供本地检查。项目首页使用示例任务和模拟读数，发布截图前请逐张检查隐私信息。
