[English](../ProviderComparison.md) · **简体中文**

[← 返回 Agent Orbit](../../README.zh-CN.md) · [本机用量](LocalUsage.md) · [连接服务](Plans.md)

# 十二家服务的数据来源对照

参考 [Javis603/token-monitor 的固定版本](https://github.com/Javis603/token-monitor/tree/c32323287a6262f8e1fddb60a7b855c8aee91baa)。表中链接指向该版本的实现或说明。星轨沿用 Swift 本机读取器、已有 CLI 登录和用户主动连接的账号，未引入对方的常驻程序。各列描述代码支持范围，实际返回内容受客户端版本、地区、套餐和登录状态影响。

| 服务 | 参考项目如何读取 | 星轨采用的做法 | 范围和限制 |
|---|---|---|---|
| ChatGPT / Codex | [本地会话及归档][codex]、[账户与 CLI 额度][codex-plan] | 累计值取差，只有单次计数时更新基线，去掉当前目录与归档的同名副本。历史可用时优先账户日记录 | 账户日记录没有缓存分项，命中率仅代表相应日期的本机样本。普通 ChatGPT 聊天未必有逐条 Token |
| Claude | [Claude Code、桌面保留记录与多种额度来源][claude] | 同一回复的流式快照只计一份，识别缓存读取和两种有效期的写入。额度使用现有桌面数据 | 普通聊天依赖可读的周额度与本机回复事件。免费或未识别的套餐可能没有有效读数 |
| Gemini | [CLI 日志][gemini]、[网页额度][gemini-plan]和 [Antigravity][agy] | 读取 `chats` 中的 `session-` 和 UUID 文件，同一 UUID 只取一份。优先消息用量，缺失时取模型汇总。普通聊天与 Antigravity 分开读额度 | 普通聊天按周额度换算。已删除的 CLI 日志不能靠账号额度还原 |
| Grok | [Build 日志][grok]、[CLI 和账单接口][grok-plan] | 优先逐轮记录，补会话总量差额，缺明细时检查统一日志。兼容新旧账单窗口 | 未自动提取网页登录凭据。普通聊天或其他设备消耗未必写入 Build 日志 |
| DeepSeek | [Harness 会话][dsh]、[余额变化和可选网页工具费用][deep-plan] | 按步骤处理修正和重试。分支仅计可确认的新增用量，不重复生成任务。核对本机记录、导入、转发、可归属的 Claude Code 调用和旧版保存的平台日汇总 | 跳过继承边界不明的分支。Key 只查余额，余额变化无法反推 Token 与缓存。Build 25 已移除开放平台网页同步 |
| Kimi | [Code 和 Work 的会话记录][kimi]、[编程及网页额度][kimi-plan] | 补 Work 内置会话目录。识别新旧字段，优先使用周额度明细，月度 Code 子项不重复计入 | Work 纯任务总数没有缓存分项。网页会员与编程额度取决于各自可用来源 |
| MiniMax | [Code 运行时及会话][mini]、[多种套餐和余额][mini-plan] | 各配置分别比较数据库与去重后的会话、快照，取总量较大的一方。识别 M Plan 通用额度、百分比上限及重置时间 | 支持国内及国际套餐、可用钱包和已登录的 mmx。视频与语音池未纳入文本额度 |
| 智谱 GLM | [ZCode 日志][zcode]、[套餐、MCP 和余额][zai] | 查本机用量库或会话。国内个人套餐的 MCP 工具池独立显示。按北京时间核对今天和昨天的模型用量与缓存 | 不将积分当 Token。支持国内个人与国际 Z.ai 的可读额度和余额。未自动读取 ZCode 登录凭据，团队席位未接入 |
| 千问 | [Qwen CLI][qwen]、[百炼 CLI 与控制台][alibaba] | 从助手回复提取用量，避免重复加推理。百炼先查 Token Plan 和 Coding Plan，均不可用时尝试国内个人额度 | 不读取团队席位清单或导入控制台 Cookie。订阅比例不能还原历史 Token |
| 豆包 | [火山方舟 CLI][ark]、[平台 API][ark-plan] | 通过 arkcli 查询已订阅的个人套餐，优先 Agent Plan。读取近七天按小时汇总的 Token，剔除非 Token 数据 | Coding Plan 只读额度。豆包会员另看订阅网页，无法从中还原方舟 API 记录 |
| 腾讯 AI / 混元 | [CodeBuddy 与 WorkBuddy 用量][buddy]、[WorkBuddy 额度][buddy-plan]。未找到混元 TokenHub 专属适配 | 两款客户端的本机记录归入腾讯 AI。腾讯云套餐沿用 [TokenHub 个人版接口](https://cloud.tencent.com/document/api/1823/140967)，不把套餐总量加进今日曲线 | 本机可能调用其他模型。缓存与输入关系不明时隐藏套餐 Token。可用 WorkBuddy 个人访问令牌读取积分，积分与现金分开 |
| 百度千帆 | 在该版本的[服务列表][catalog]与提供方实现中未找到千帆专属适配 | 保留星轨已有的授权订阅页读取，识别有明确方向和周期的额度 | 需保持用量页打开。未接入可核实的账号历史 Token、缓存或关页同步来源 |

## 指标与验证

- [参考项目][catalog]分别描述输出速度与总消耗。星轨按[近 10 秒新增输出](../../Sources/OutputRate.swift)显示 tok/s，仅使用带时间的输出分项。近 60 秒的总增量独立显示为 tok/min。另在[最近结束的任务](../../Sources/TaskList.swift)中以任务总 Token 除以实际经过秒数，包含工具与等待时间。缺少可靠计数或起止时间时隐藏任务均速。
- 缓存按有计数的输入 Token 加权。无法拆分的总量、仅有余额或订阅百分比的记录不参与命中率。[计算规则](LocalUsage.md)
- [原生用量](../../Tests/TokenTests.swift)、[本机日志](../../Tests/LocalUsageTests.swift)、[Harness 分支与任务](../../Tests/DatabaseTurnsTests.swift)和[套餐](../../Tests/PlanFetchTests.swift)的样例测试覆盖格式、去重与换算。各地区、各档位仍需分别登录验证。[DeepSeek 旧版账本](DeepSeek.md#旧版账本)另有说明。

[codex]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/codex.rs
[codex-plan]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/codex/limits.js
[claude]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/docs/providers/claude.md
[gemini]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/gemini.rs
[gemini-plan]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/gemini/limits.js
[agy]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/docs/providers/antigravity.md
[grok]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/grok.rs
[grok-plan]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/grok/limits.js
[dsh]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/dsh.rs
[deep-plan]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/docs/providers/deepseek.md
[kimi]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/docs/providers/kimi.md
[kimi-plan]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/kimi/limits.js
[mini]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/mcode.rs
[mini-plan]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/minimax/limits.js
[zcode]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/zcode.rs
[zai]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/zai/limits.js
[qwen]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/qwen.rs
[alibaba]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/alibaba/cli.js
[ark]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/volcengine/arkcli.js
[ark-plan]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/volcengine/limits.js
[buddy]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/tencent_buddy.rs
[buddy-plan]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/workbuddy/limits.js
[catalog]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/README.md
