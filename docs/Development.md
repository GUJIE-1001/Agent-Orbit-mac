[← 返回 Agent Orbit](../README.md)

# 构建与测试

## 目录

| 路径 | 用途 |
| --- | --- |
| [Sources/Controller.swift](../Sources/Controller.swift) | 面板状态、客户端切换、提醒队列与计时器 |
| [Sources/Permission.swift](../Sources/Permission.swift) | 桌面权限控件、请求定位和等待回答提醒 |
| [Sources/IslandView.swift](../Sources/IslandView.swift) | Retina 绘制、局部更新和点击区域 |
| [Sources/Panel.swift](../Sources/Panel.swift) · [TaskList.swift](../Sources/TaskList.swift) | 玻璃遮罩、展开与收起动画、两列原生滚动视图 |
| [Sources/Tokens.swift](../Sources/Tokens.swift) · [Archive.cjs](../Sources/Archive.cjs) · [Chart.swift](../Sources/Chart.swift) | 会话增量索引、压缩归档读取、时间序列与图表 |
| [Sources/ClaudeTokens.swift](../Sources/ClaudeTokens.swift) | Claude 周额度增量、桌面回复归属和 Claude Code 用量解析 |
| [Sources/WindowVisibility.swift](../Sources/WindowVisibility.swift) | 当前屏幕的窗口遮挡判断与刘海显隐 |
| [Sources/Model.swift](../Sources/Model.swift) | 客户端标识、额度、任务和系统内存 |
| [Sources/Codex.swift](../Sources/Codex.swift) · [Clients.swift](../Sources/Clients.swift) | 只读任务数据库、本地日志和用量读取 |
| [Sources/VisibleStatus.swift](../Sources/VisibleStatus.swift) · [GeminiUsage.swift](../Sources/GeminiUsage.swift) | 辅助功能控件识别、桌面用量解析及缓存 |
| [Sources/Antigravity.swift](../Sources/Antigravity.swift) | 按需查询独立的 Gemini 模型额度 |
| [Sources/ChromeUsage.swift](../Sources/ChromeUsage.swift) · [UsageSchedule.swift](../Sources/UsageSchedule.swift) | 本机通信、用量校验与查询调度 |
| [Browser/](../Browser/) | Chrome Manifest V3 扩展、C 通信程序和安装脚本 |
| [Sources/IdleNotch.swift](../Sources/IdleNotch.swift) · [OrbitArt.swift](../OrbitArt.swift) | 实体刘海悬停、图标轨道与构建时生成的光环底图 |
| [Icon.swift](../Icon.swift) · [Assets/](../Assets/) | 应用图标生成和客户端图标许可 |
| [Tests/](../Tests/) | Swift、JavaScript、Python 测试 |
| [docs/images/](images/) | 2.0.7 首页、安装实拍及 1.3 版示例图 |

## 主应用

所有命令均在仓库根目录运行。目标为 `arm64-apple-macosx14.0`。构建脚本调用 Apple 命令行工具中的 Swift 编译器、图标工具与本地签名工具。

```bash
bash test.sh
bash verify.sh
bash verify.sh --profile
bash verify.sh --profile --orbit
bash build.sh
```

- `bash test.sh` 检查额度窗口、日期跨年、任务取消、结束去重、窗口遮挡、Token 去重和增量读取。基础测试使用模拟记录。
- `bash test.sh --ax` 额外在屏幕外创建三个客户端的模拟授权窗口，检查跨窗口误配、前后台切换、请求消失和去重。需要给运行测试的终端辅助功能权限。测试不会操作真实客户端。
- `bash verify.sh` 在 macOS 图形会话中运行，检查面板点击、任务滚动、语言切换、图表与动画。检查图来自实际图层，保存在 `build/verification/`。模糊背景由窗口合成器提供，透明 PNG 不包含桌面。
- `bash verify.sh --profile` 启动独立的优化构建，使用 1 个模拟进行中任务、32 个最近任务和 180 天数据。先切换十次内存明细，再循环三次概览、任务、图表和收起，最后等待资源释放。测试不会向客户端发送消息。
- `bash build.sh` 输出 `build/Agent-Orbit.zip`。编译缓存、检查图和生成物保存在 Git 忽略的 `build/` 下，临时构建目录在退出时清理。应用采用本地临时签名，未经 Apple 公证。更换构建后请检查系统辅助功能授权。

### 权限和选择题提醒

权限识别复用辅助功能授权。每个正在运行的客户端有一个观察器，后台收到的事件合并处理，窗口遍历在串行低优先级队列执行。启动时额外复查一次，只有后台任务或已知请求存在时才每 3 秒补查。每次最多检查 5 个窗口，每窗最多 210 个节点。权限按钮要在邻近的控件组中形成配对，单独的「允许」或通用的「确认 / 取消」不会触发。客户端版本、语言或控件结构变化可能影响识别。

点击时重新检查控件与原窗口的归属，恢复最小化窗口并定位请求。可用的会话链接仅由已校验的会话 UUID 构造，参见 [Codex](https://learn.chatgpt.com/docs/reference/commands?shortcut-platform=windows&surface=web) 与 [Claude](https://support.claude.com/en/articles/14729294-open-claude-desktop-with-a-link) 的链接说明。不会按下授权按钮。

Codex 复用任务文件变更通知，增量处理进行中的记录。每次最多读取末尾 256 KiB，跳过未写完的行。识别 `request_user_input` 和 `request_user_input_async`，异步接收回执不会清除请求。匹配到实际回答、请求失败或对应轮次结束后撤下提醒。程序在提问很久后才启动，或一次写入超过读取范围，可能漏掉较早的请求。

### 待机悬停

只在带实体刘海的屏幕上启用。没有任务和可见客户端时，工作台退出屏幕，鼠标感应区缩到摄像头遮挡范围内。系统跟踪鼠标进出，无需轮询位置或新增辅助功能授权。鼠标悬停时才加载光环底图并启动 Core Animation，图标每 9.6 秒转一圈。光环底图在构建时预先裁出底部圆角。鼠标离开时立即移除轨道与图标，空的黑色外框在 0.22 秒内收回。点击、出现任务或客户端窗口时，直接释放待机图层。系统开启「减弱动态效果」时不旋转。

`bash verify.sh --profile --orbit` 在屏幕外比较待机、持续悬停 5 秒、再次隐藏 5 秒及连续 12 次快速进出的开销。测量只覆盖测试进程，不包含窗口服务器和 GPU。应用继续使用原有的 bundle ID、偏好设置、用量缓存、Chrome 扩展身份及通信目录，升级时无需重建账本。

### 如何比较资源占用

用相同的 Mac、屏幕缩放和辅助功能设置分别运行多次 `bash verify.sh --profile`。每次启动新进程，按阶段比较数据。不要将首次展开前的数值与多轮切页后的数值混用。

| 输出 | 含义 |
| --- | --- |
| `footprint` | 采样时该进程的物理内存占用，单位为 MiB |
| `high-water` | 从启动至采样时的最高物理内存占用。收起后请看 `footprint` |
| `CPU +` | 自上次采样以来该进程的用户态和内核态 CPU 时间，单位为毫秒 |

这项测试隔离了界面开销。它不包括客户端、窗口服务器、实际日志读取和首次建立压缩归档索引时的辅助进程。应用按需调用 ChatGPT 自带的 Node 读取 Zstandard 格式的 Codex 归档。缺少解压支持时，图表会提示部分记录无法读取。

展开时按需读取会话目录，任务进行中每三秒检查最近写入的未压缩文件，目录和新会话在展开、任务变化和每分钟刷新时重新发现。只追加的 Codex 文件从上次完整行的末尾继续读取。缓存位于 `~/Library/Caches/local.clearlove.AgentIsland/tokens-v2.plist`，保存文件标识和时间戳、读取位置、计数与任务编号。常规收起状态不轮询会话目录，收到可计量的任务结束事件时会按需刷新。

### Codex 账户与本机记录

多日用量页通过 ChatGPT 自带的 `codex app-server --stdio` 调用只读方法 `account/usage/read`。首次打开时异步查询，成功后 15 分钟内复用，失败后至少间隔 90 秒再试。手动刷新 ChatGPT 额度会使旧统计失效。收起时不轮询账户历史。额度与历史查询通过同一串行队列执行。

- 「全部」优先显示 `summary.lifetimeTokens`。图表和其他历史时段使用 `dailyUsageBuckets`，按返回的日历日期分组。末尾没有上报的日期不画成零。分日合计与累计不一致时保留累计并提示图表不完整。
- 本机索引负责今天和单个任务。账户接口不可用时，历史页显示本机记录。每个时段只选一种 Codex 数据源，避免同一会话被计算两次。

### Claude 普通聊天与 Claude Code

- 桌面端的 `plan-usage-history.json` 提供时间、组织和用量采样。组织标识仅保留本机摘要，切换组织后重新建立起点。仅解析当前组织、同一周重置窗口的 `seven_day.utilization`，保存到小数点后四位。空记录清除额度。五小时额度和模型单独额度不参与换算。
- `ClaudeLedger` 以首次读数为起点，按增量对应的订阅档位计算，忽略旧读数与重复事件。观测到的本机回复可先于或者晚于用量更新。跨周后保留历史小时合计及最近的任务用量。切换套餐不会用新的基准重算旧任务。
- `~/.claude/projects` 下的 JSONL 记录按 assistant 消息 ID 去重。输入、输出、缓存创建及缓存读取合计，按前一条用户输入归组，工具返回不单独开任务。缓存保留计数、时间与消息 ID，不保留消息正文。首轮会重读旧版仅保存小时计数的 Code 文件。常规追加只处理上次读完的行之后的内容。
- 单独发生的 Code 消耗只记本机日志。混合时段的普通聊天数量按 `max(0, 周增量换算值 − 同期 Code 日志数)` 分配。后到的日志可修正当周归属。共享额度无法精确还原逐条消耗。`Tests/ClaudeTokenTests.swift` 包含小数、重放、混合任务、重置、升级和图表一致性模拟。

### Antigravity 计数

索引定位到 `~/.gemini/antigravity/brain/<会话 UUID>/.system_generated/logs/`。每个会话只读取 `transcript.jsonl`，主文件缺失或为空时改读 `transcript_full.jsonl`。不遍历 `chunks` 分片和项目文件。

只统计 Gemini 模型的调用记录。会话内相同 `step_index` 取最后一次有效计数，分别累加输入、缓存读取、输出。失败步骤如有实际用量也纳入。按最近的前置 USER_INPUT 分组。没有用户输入的系统会话合为一项。只重读发生变化的文件，复用原有本机索引缓存，不额外保存对话文本或启动定时器。

概览切到 Antigravity 后在后台队列调用 `agy usage --json`，仅读取 Gemini 模型组的有效窗口。忽略第三方模型和额外点数。切换回来、收起或进入其他页面时不会继续轮询。自动读取间隔至少三分钟，手动刷新可提前查询。当 Gemini 提供有效账号标记时，使用同一个可执行文件的 `agy login --status` 结果比对。仅同账号时复用 Gemini 的会员名，额度和重置时间仍由 Antigravity 提供。扩展进程生成随机盐，账号摘要仅在内存中比对。扩展在读取套餐或周重置时间发生变化时重新核对账号字段，同一窗口下的比对缓存最多复用 15 分钟。失败时仍可读取独立额度。

概览的 Antigravity 今日用量从去重后的小时计数中按本地日历查找，使用当天图表的小时序列，兼容夏令时变化。该值已包含在 Gemini 合计中，切换视图不会再次累加，也不会重读日志。

### Gemini 普通聊天

- 使用有效七天窗口的已用百分点，忽略五小时窗口。首次启动时，除当前日志外，最多回读六份相关诊断日志的末尾，各限 4 MiB。只取任务时间，历史任务不会触发通知。
- GeminiLedger 按周重置时间和采样时间拒绝重复读数、过期数据和重叠窗口。同一次增量按聊天开始时间去重后均分，整数余数按时间顺序分配。百分比相同时，只有新增的完成记录会参与最近一笔的分摊。
- `geminiTokenLedger` 保存数值、时间和每笔增量对应的档位。旧版的 `geminiWeeklyBasis` 不参与识别。2.0.3 的当周读数只在周窗口匹配且套餐得到确认后迁移一次。切换套餐只影响新读数，进入下个周期时保留往期小时合计和最近的任务计数。
- 仅解析 `getUsageInfo` 的当前订阅字段。`TIER2` 和 `TIER_NEON` 均按 Ultra 处理。明确的 5×、20× 或用户点按后从 Google One 当前方案标题确认的档位可参与换算。沿用 Ultra 倍率要求周重置时刻完全一致，明确变更或浏览器不再返回套餐时清除。
- 套餐与额度窗口分别测试。模拟数据覆盖 Codex Pro、Plus、Team、Business、Free 和 Enterprise，Claude Free、Pro、Max、Ultra、Team 和 Enterprise，Gemini Free、Plus、Pro、Ultra 和两种倍率，以及缺失、过期和冲突读数。模拟覆盖不代表使用每种付费账号做过实测。
- TokenBook.series 合并普通聊天、Antigravity 和 Gemini CLI 的小时计数。单条聊天按时间匹配，Antigravity 单独按会话及输入步骤匹配，两条路径不会相加。

## Chrome 扩展与本机通信

扩展的离线测试需要 Python 3 和较新的 Node.js，已用 Node.js 24 验证。

```bash
bash Browser/build.sh
bash Browser/test.sh
```

这些命令构建 `build/GeminiLink` 和 `build/Agent-Orbit-Gemini-macOS-arm64.zip`。解压 ZIP，双击安装器即可为当前用户安装或更新。测试会用独立目录验证首装、升级、重复安装、文件冲突回滚和降级保护，并用模拟响应检查百分比换算、重置时间、重连、退避、并发任务合并和本机通信。测试使用临时目录，无需登录 Chrome。实际安装另见 [Gemini 后台同步](Gemini.md)。

[扩展清单](../Browser/GeminiBridge/manifest.json)中的 `key` 是用于固定扩展 ID 的公开密钥。注册程序会核对 [extension-id.txt](../Browser/Native/extension-id.txt)，本机通信程序只接受匹配的扩展来源。修改标识时应一起检查清单、注册程序、扩展和测试。

<details>
<summary><strong>可选的本机验证</strong></summary>

以下操作会读取本机可用状态。使用个人账号进行验证时，请避免把日志、标题、真实额度和重置时间提交到仓库。

```bash
# 查询本机任务状态和可见窗口
bash test.sh --local

# 验证归档读取与本机用量页面，输出可能包含个人数据
bash verify.sh --local

# 通过已登录客户端在线核对累计、分日合计和面板读数
bash verify.sh --local --live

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
