[English](../AgentCapabilities.md) · **简体中文**

[← 返回星轨](../../README.zh-CN.md) · [逐家数据来源与参考代码](ProviderComparison.md) · [任务接入](Tasks.md)

# 星轨能读到什么

## 3.2.0 Build 38 · 按产品与来源核对

下表按 **19 家服务** 分组，同一家有多个产品时分行说明。一个服务有额度读数，并不代表它的所有产品都提供历史、单次用量或任务状态。

- **实测** 表示在这台 Mac 上用真实数据核对过该项。未标实测的读取能力已有实现，依据代码和模拟样例判断，尚不能保证每个账号都能读到。
- **换算** 表示用实际额度变化分摊，可能和真实 Token 不同。**条件** 表示输入字段、控件或授权缺失时没有读数。**—** 表示此来源没有接入该能力。测试数据只用于回归和预览，不填入真实账本。

### 额度和 Token

| 产品或来源 | 剩余额度与重置 | 历史 Token | 输入缓存命中率 | 单次任务 Token |
|---|---|---|---|---|
| OpenAI · Codex | **实测**周额度。按套餐显示 5 小时窗口，Pro 隐藏此项 | **实测**本机记录，含归档。多日优先账号日汇总 | **实测**本机样本，账号日表无分项 | **实测**匹配轮次编号 |
| OpenAI · ChatGPT 普通聊天 | 共用 Codex 卡片 | — | — | — |
| Claude 桌面聊天 | 条件，**实测**当前账号无额度数据 | 有周读数与回复事件时换算 | — | 换算 |
| Claude Code / 桌面 Code 会话 | 沿用 Claude 桌面来源 | 本机保留的回复记录 | 有缓存读写计数时可算 | 按用户输入归组 |
| Gemini 桌面聊天 | **实测** 5 小时与周额度 | 已知会员档位时用周额度换算 | — | 换算 |
| Gemini CLI | — | 本机消息或模型汇总 | 条件，需缓存分项 | — |
| Antigravity | 本地 `language_server` Connect-RPC 独立额度池（免装 `agy`）或已登录 `agy` | 本机 Gemini / Claude / GPT 步骤 + 已删会话归档 | 条件，支持 `cache_read_tokens` | 按用户输入归组 |
| Grok Build | CLI 或账单周期 | 本机逐轮、会话或推理日志 | 条件，需缓存分项 | 结束记录或唯一匹配的用量行 |
| DeepSeek Harness | 本机日志无套餐。授权客户端有明确额度控件时可补充 | **实测**本机会话，归入 DeepSeek | **实测**本机样本 | **实测**有计数的历史主任务 |
| DeepSeek API | Key 读余额，按量计费无周期 | **实测**旧版平台历史只读保留。新增可用账单、响应和本机转发 | **实测**已导入记录。响应需提供分项 | 逐请求或调用方明确归组 |
| Kimi Code | 国内或国际订阅 Key，按实际返回的 5 小时、日、周、月窗口 | 本机会话 | 条件，需缓存分项 | 主会话本轮用量 |
| Kimi Work | 可连接会员订阅网页。Moonshot API 另查余额 | **实测**桌面完成记录，另读内置会话 | 条件，单有任务总量无法计算 | **实测**完成事件带计数时有值 |
| MiniMax Code / M Plan | 国内或国际 Key、mmx。按返回显示用量窗口与余额 | 本机数据库、会话和快照 | 条件，需缓存分项 | v2 数据库按轮次匹配 |
| 智谱 ZCode / GLM | 国内 GLM 或国际 Z.ai 套餐与余额，MCP 单列 | 本机记录，另查北京时区今、昨两天的模型合计 | 本机分项或与合计吻合的套餐分项 | 主会话用量表 |
| 千问 Qwen Code / 百炼 | 通过百炼 CLI 查个人套餐 | Qwen Code 本机助手消息 | 条件，需缓存分项 | 本轮助手消息去重 |
| 豆包 / 火山方舟 | 豆包会员看网页，方舟用 arkcli | 仅方舟个人 Agent Plan 近 7 天小时汇总。Coding Plan 无此明细 | — | — |
| 腾讯 CodeBuddy | — | 本机记录，可含其他模型 | 条件，数据库仅有总数时不可算 | 可匹配的本机轮次 |
| WorkBuddy（独立服务） | WorkBuddy 个人积分，需专用访问令牌 | `~/.workbuddy` 本机会话 | 条件，需明细记录 | 可匹配的本机轮次 |
| 腾讯混元 / TokenHub | 腾讯云个人套餐 | 仅有可核对的套餐总量，不进每日曲线 | 条件，需明确输入和缓存关系 | — |
| 百度千帆 | 授权订阅页面可见的额度与周期 | — | — | — |
| Hermes Agent | — | `~/.hermes/state.db` 只读多模型会话 + 归档 | 条件，需缓存分项 | 本机轮次活动 |
| OpenClaw | — | `~/.openclaw` 会话 JSONL + 归档 | 条件，需缓存分项 | 本机轮次活动 |
| OpenCode | — | 本机 SQLite 数据库与历史消息 + 归档 | 条件，需缓存分项 | 本机轮次活动 |
| Cursor | — | 只读本机 Cursor Agent 会话记录 + 归档 | 条件，需缓存分项 | 本机轮次活动 |
| GitHub Copilot | — | 只读 `~/.copilot/session-state` 日志 + 归档 | 条件，需缓存分项 | 本机轮次活动 |

**统计边界**　上表的单次用量指对应来源直接提供或换算的结果。桌面或授权聊天页明确写出本次总量时，还能补到该条任务，不能补全整段历史。订阅页仅取可见额度，需保留已授权页面。只有来源明确给出重置时刻才显示倒计时。缓存命中率按有记录的输入 Token 加权，不把缺失当成零。部分本机目录可能混用多个账号或模型。详见[本机统计和去重](LocalUsage.md)与[套餐说明](Plans.md)。

### 提醒与实时速度

星轨把过去 10 秒内新记录的输出 Token 除以 10，得到 **tok/s**。不计输入和缓存。只有总消耗增量时改看过去 60 秒的 tok/min。旧账单和会员百分比不用于测速。客户端若只在回复结束时结算，速度会在结算时集中出现。两种读数各自到期后清空。任务日志的「均」是整轮总消耗除以耗时，含输入、工具和等待。两者不宜互相比较。

[实现与去重](../../Sources/OutputRate.swift)使用文件变更和请求事件，独立于用量账本。相同标识只计新增部分。DeepSeek Harness 和转发请求缺少共同标识时，同一窗口取较大值，可能低估两路并行的独立请求。下表最后一列按 [Token Monitor 的速度清单][signals] 核对，未列出仅表示其文档未明确承诺。

| 产品 | 完成 | 异常 | 权限授权 | 等待回答 | 星轨近 10 秒输出 | 参考项目列出输出测速 |
|---|---|---|---|---|---|---|
| Codex | 轮次状态 | 轮次状态 | 桌面控件 | 本机提问与回答事件 | **实测**本机输出增量 | 有 |
| ChatGPT 普通聊天 | 条件，可能只能确认已结束 | — | 共用桌面端可识别的控件 | — | — | 未列出 |
| Claude 桌面聊天 | 条件，依赖桌面状态 | — | 桌面控件 | — | — | 未列出 |
| Claude Code | 最终回复 | 明确错误 | 桌面控件 | AskUserQuestion | 本机回复分项 | 有 |
| Gemini 桌面聊天 | 桌面日志 | 桌面日志 | 桌面控件 | — | — | 未列出 |
| Gemini CLI | — | — | — | — | 本机消息分项 | 未列出 |
| Antigravity | 会话状态或步骤 | 明确错误 | — | 工具提问 | Gemini 步骤分项 | 有 |
| Grok Build | 轮次状态 | 停止原因 | 条件 | 条件 | — | 未列出 |
| DeepSeek Harness | 主会话日志 | 主会话日志 | 交互事件 | 问答事件 | 本机会话分项 | 有 |
| DeepSeek API | 启用逐请求提醒 | 请求错误 | 调用方上报 | 调用方上报 | 转发响应、标明模型的 Claude Code 记录 | 未列出 |
| Kimi Code | 结束原因 | 结束原因 | 审批事件 | 提问事件 | 新版 wire 记录 | 有，清单写作 Kimi |
| Kimi Work | **实测**桌面完成事件 | 桌面事件 | 条件 | 条件 | — | 未单列 |
| MiniMax Code | v2 数据库 | v2 数据库 | 条件 | 同步问答记录 | v2 有时间的分项 | 未列出 |
| 智谱 ZCode | 轮次状态 | 轮次状态 | 条件 | 条件 | 能关联轮次的用量分项 | 有，限 ZCode CLI |
| 千问 Qwen Code | 轮次或检查点 | 轮次结果 | 明确等待审批时 | 关联到提问工具时 | 助手消息输出 | 未列出 |
| CodeBuddy / WorkBuddy | 本机轮次 | 明确停止原因 | 桌面控件 | 关联提问 | 有时间的输出分项 | 见[本机记录][buddy] |
| 豆包、腾讯 AI、百度千帆及新增服务的普通聊天 | 条件 | 条件 | 条件 | 条件 | — | 未列出 |

**提醒条件**　桌面需授权辅助功能，网页需单独授权当前聊天页，且页面提供明确控件或状态。网页刷新或关闭会中止观察。命令行没有可辨认的控件时，需有相应日志事件，或由上层程序主动上报。新增九家服务均可用 `orbit-task` 补充状态与任务总量。此类上报不等同于自动读取。腾讯两款开发工具的旧版汇总数据库可能没有轮次。Antigravity 缺少会话状态时可能把中间步骤误判为结束。历史补记、主动取消不会触发新任务完成提醒。

### 真机验证边界

| 本机记录 | 实际确认的范围 |
|---|---|
| Build 18 | Kimi Work 的一条真实任务出现完成提醒，单次计数与任务日志、Token 页一致。没有触发真实权限、问答或异常。DeepSeek Harness 已核对历史用量和缓存 |
| Build 23–24 | DeepSeek 平台旧记录与本机来源合并后，升级前后总量与命中率一致。Google 登录账号在关页后未能可靠刷新。新增与重放使用隔离样例 |
| Build 24 | 右栏实际读到 ChatGPT Pro 周额度、可归属的任务用量和本机缓存率，Gemini Pro 读到两种额度。测试用 Claude 账号未返回可读额度 |
| Build 25 | 实机切换边缘停靠、菜单栏和独立窗口。核对 DeepSeek 旧平台账本与本机合并历史。发现 Codex 持续写入时目录通知可能滞后 |
| Build 26 | 复用任务的文件写入通知后，边栏与单服务页可看到运行中的 Codex 输出速率。DeepSeek 总量和命中率与升级前一致 |
| Build 27 | 安装版边栏实测 Codex 近期输出更新。保留当前服务及点击累计用量查看全部历史两项由界面样例验证 |
| Build 28 | 实测刘海、边栏和窗口能显示输出速度，周额度与上下文分开。排行榜可切换综合与前端开源许可。旧任务的主会话与子会话合计校验发现原先只读一个文件的问题 |
| Build 29 | 核对大额历史任务，子会话和主会话的输入输出相加等于总量。发现大额分钟速率会截断单位 |
| Build 30 | 缩短大数值，为速率单位预留宽度。含 960k tok/min 的原生界面已加入回归 |
| Build 31–32 | 按活动任务和运行状态调整排序。临时打开主窗可返回原形态。年度热力图按本地日历逐日显示。[排行榜](Rankings.md)分开显示多基准、编程任务和对话偏好 |
| Build 33 (v3.1.0) | Antigravity 独立拆分与热安装客户端自动注册、第五形态「悬浮球」、四套全局主题（液态玻璃/浅色/深色/暖色）、Bento 窗口布局、3D 光学玻璃琉璃天际线与周列聚焦热力图、120Hz 仿 Dot 菜单栏滑动、桌面 AX 与 CLI 钩子原地审批、16 服务上下文余量追踪、已删会话归档及 Hermes/OpenClaw/OpenCode/Cursor/Copilot/WorkBuddy 适配（333 项单测 + 312 项 UI 夹具核查全过） |
| Build 34–38 (v3.2.0) | 新增按项目统计、API 价格对比、会话与并行时间轴、用量预警、请求收件箱、战报和脉冲星河。Build 38 通过 429 项功能检查和 706 项界面断言。各客户端实测范围仍以上表为准。 |

Build 25 已移除 DeepSeek 开放平台登录、点击导入和关页自动同步。旧版在用量页打开时成功读取过一次，关页后无法可靠更新。已保存的历史仍参与合并，API Key 只能查余额。

上述记录来自本机保留的各版实测报告。其余功能可核对[原生计量](../../Tests/TokenTests.swift)、[本机用量](../../Tests/LocalUsageTests.swift)、[套餐](../../Tests/PlanFetchTests.swift)、[轮次](../../Tests/CodeTurnsTests.swift)、[数据库与 Harness](../../Tests/DatabaseTurnsTests.swift)、[桌面控件](../../Tests/ProviderWindowTests.swift)和[网页任务](../../Tests/turns.mjs)测试。样例通过只能证明这些格式能被解析。

## Build 28–30 的七项改动

对照 [Token Monitor][catalog] 的数据来源与交互，使用 Swift 和原有账本实现。详细条件见[来源对照](ProviderComparison.md)。样例验证范围见[任务接入](Tasks.md)、[套餐](Plans.md)与[开发测试](Development.md)。

| 功能 | 参考做法 | 星轨实现和限制 |
|---|---|---|
| 两种速度 | [输出与消耗][signals] | 输出用近 10 秒新增输出量除以 10，消耗用近 60 秒总增量。没有分项就不显示输出速度 |
| 新增本机任务 | [腾讯双客户端][buddy]、[原生状态][signals] | Claude Code、Antigravity、CodeBuddy 和 WorkBuddy 按上表接入。旧历史静默补记 |
| 上下文剩余 | [上下文][signals] | 用同一轮可核对的已用量与上限计算，30 分钟后失效。没有容量字段时隐藏 |
| 任务明细 | [会话归组][sessions] | 点击任务行按需读取分项和子任务数。命中已包含在输入内，子任务不会再整笔叠加 |
| 菜单栏 | [自选指标][menu] | 自动、仅图标，或在额度、重置、输出、消耗、任务数中按顺序组合至多三项。授权和问答优先 |
| 套餐与余额 | [MiniMax][mini]、[智谱][zai]、[WorkBuddy][workbuddy] | 按已授权地区显示返回值。区分套餐、钱包与积分，不跨账号合并余额 |
| 今日消费 | [余额估算][deep] | 金额仅显示币种符号和数值。缺少官方当日消费时按当日同账号余额下降估算，无法据此反推历史 Token 或命中率 |

### 参考项目怎样计算输出速度

| 来源 | 可借鉴的计时依据 |
|---|---|
| [Codex][codex-time] | 用同一请求的用量记录匹配时间。计数可能在工具结束后才写入，模型和工具也可能并行 |
| [Kimi][kimi-time] | 配对请求和用量事件，缺失时核对同一步骤的首字等待与流式时长。只有会话合计时不测速 |
| [DeepSeek Harness][dsh-time] | 以同一轮、同一步的开始时间和用量结算时间计算 |
| [智谱 ZCode][zcode-time] | 读取数据库里单次调用的有效耗时。缺少耗时不填零 |

参考项目用请求耗时计算的输出速度与星轨的 10 秒均值口径不同。上面这些来源可能在请求结束后才写入输出 Token。界面可以在落盘后立即更新最近一次速率，无法用结算记录还原生成期间每一秒实际输出的 Token 数。

**可以放弃的路径**　不再依赖 DeepSeek 的隐藏页面与 Google 内嵌登录，不从余额倒推历史用量。参考项目的可选控制台字段只涉及搜索和网页抓取费用，文档说明私有接口未经实机验证。千帆在所核版本未找到专用读取器，可保留现有订阅页。没有明确输出计数、时间、额度或缓存分项的来源，直接省略对应指标。Codex 的[第三方重置预测][forecast]应与官方给出的重置时刻严格区分。

[catalog]: https://github.com/Javis603/token-monitor/tree/c32323287a6262f8e1fddb60a7b855c8aee91baa
[signals]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/README.md#L345-L360
[sessions]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/README.md#L194-L196
[menu]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/README.md#L232
[forecast]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/README.md#L208
[deep]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/docs/providers/deepseek.md
[buddy]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/tencent_buddy.rs
[workbuddy]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/workbuddy/limits.js
[mini]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/minimax/limits.js
[zai]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/zai/limits.js
[codex-time]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/codex_timing.rs#L1-L6
[kimi-time]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/docs/providers/kimi.md#L43-L54
[dsh-time]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/dsh.rs#L17-L22
[zcode-time]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/zcode.rs#L451-L464
