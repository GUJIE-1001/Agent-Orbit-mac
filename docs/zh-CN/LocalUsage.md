[English](../LocalUsage.md) · **简体中文**

[← 返回 Agent Orbit](../../README.zh-CN.md) · [连接服务](Plans.md) · [十二家服务对照](ProviderComparison.md)

# 本机用量与缓存命中率

在「Token」页选择服务，再点「全部」查看历史。检测到支持本机记录的客户端后，星轨会自动读取已有用量，无需再运行任务或填写密钥。切换额度来源保留本机读取，在服务详情中点「停用」可关闭。

本机多个账号共用记录目录时，数字会合并。其他设备上的任务、已删除的历史、没有保存用量的回复可能缺失。判断数据是否完整时，请同时核对所选日期、账户和下表中的来源。

## ChatGPT、Claude 和 Gemini

| 来源 | 读取位置 | 计数与去重 |
|---|---|---|
| ChatGPT / Codex | `~/.codex/sessions`、`~/.codex/archived_sessions`，含压缩归档 | 按累计用量的增量统计。只有单次用量时先记一次，累计记录追上后不再重复加入。缓存输入和推理输出已经包含在对应总量内 |
| Claude Code 与桌面端保留的 Code 会话 | `~/.claude/projects`、`~/.claude/transcripts`，以及 Claude 的 `local-agent-mode-sessions`、`claude-code-sessions` 内保存的同类目录 | 同一回复的流式记录与副本合并。输入包含未命中输入、缓存读取与写入，支持按有效期细分的写入计数。模型明确标识为 DeepSeek 的调用在启用对应服务时归入 DeepSeek |
| Gemini CLI | `~/.gemini/tmp` 下各项目 `chats` 目录里的 JSON 或 JSONL，文件名以 `session-` 开头或为 UUID | `session-<UUID>` 与同一 UUID 的副本只取最近更新的非空文件。优先读消息中的 `tokens` 或 `usageMetadata`，缺少明细时尝试模型汇总。按报告总量核对输入、缓存、工具和推理 |
| Antigravity | `~/.gemini/antigravity/brain` 下的步骤日志 | 只取 Gemini 模型步骤，按用户输入归组。同一步骤只计一次，输入包含缓存读取 |

ChatGPT 的历史页优先使用 Codex 账户日记录，今天与单次任务取本机数据。账户记录缺少缓存分项，图表只使用对应日期中有实测数据的本机输入。Claude 和 Gemini 的普通聊天按[会员额度变化换算](../../README.zh-CN.md)，不据此推算缓存或生成速度。

## 其他客户端

| 客户端 | 默认数据源 | 计数与去重 |
|---|---|---|
| [Grok Build](https://github.com/xai-org/grok-build/blob/main/crates/codegen/xai-grok-shell/src/session/usage_file.rs) | `~/.grok/sessions`、`~/.grok/agent-host/sessions` | 优先逐轮 `usage.json`，会话总量更完整时只补差额。没有有效账本时取 `updates.jsonl` 的已结束轮次。两者都没有可用记录时才读 `~/.grok/logs/unified.jsonl` |
| [Kimi Code](https://github.com/MoonshotAI/kimi-code/blob/main/docs/en/configuration/data-locations.md) | `~/.kimi-code/sessions`、`~/.kimi/sessions` | 读取 `wire.jsonl` 的 `usage.record` 与旧版 `StatusUpdate`，识别普通输入、缓存读写、输出 |
| Kimi Work | `~/Library/Application Support/kimi-desktop/daimon-share/daimon/runtime/kimi-code/home/sessions`，另读 `~/Library/Logs/kimi-desktop/main.log` | 同小时的会话用量和桌面任务汇总择大保留，不把两份直接相加。Kimi Code 记录单独合并。只有任务总数时无法还原命中率 |
| [Qwen Code](https://github.com/QwenLM/qwen-code/blob/main/docs/users/features/commands.md) | `~/.qwen/projects/*/chats/*.jsonl` | 取助手的 `usageMetadata`。优先报告总量，避免重复加推理。显式标注未报告缓存时，不按零命中计算 |
| [MiniMax Code](https://github.com/MiniMax-AI/minimax-code/blob/main/packages/local-runtime-v2/src/infra/db/schema/usage.ts) | `~/.minimax`、`~/.mavis` 及带 `-配置名` 后缀目录下的 `v2` | 优先查 `usage-state.sqlite`，缺失时查 `runtime-state.sqlite`。会话和压缩前快照按消息去重，含单独计数的 advisor 调用。每个配置取数据库和日志中总量较大的一份 |
| [智谱 ZCode](https://zcode.z.ai/cn/docs/usage-stats) | `~/.zcode/cli/db/db.sqlite`，明细缺失时查 `~/.zcode/projects` | 支持新旧 `model_usage` 表和助手用量记录。可核对缓存读写、推理与总量。套餐按小时提供的缓存分项需与同一小时模型合计一致 |
| [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness/blob/master/packages/llm/token-meter/src/usage-projection.ts) | `~/.dsh/sessions` 和 `~/.dsh/storages/session_projcache/sessions` | 明文或 Zstd 日志按结算时间分组。同一步连续修正只保留最后有效值，已结束尝试和明确重试的下一次调用另计。主会话优先用日志，快照总量更大时只取快照 |
| 腾讯 AI · CodeBuddy | `~/.codebuddy/projects`，没有可用记录时查 `~/Library/Application Support/CodeBuddyExtension/Logs` | 读取已完成消息、函数调用或 IDE 日志里的用量。同一请求优先用稳定编号去重 |
| 腾讯 AI · WorkBuddy | `~/.workbuddy`、`~/.workbuddy-ai` | 两个目录的 `projects` 会话合并去重。都没有可用明细时取 `workbuddy.db` 的会话总量，按更新时间归组，没有输入、输出和缓存分项 |

**腾讯 AI** 汇总两款本机客户端的用量，可能包含其他模型。腾讯云 TokenHub 和混元套餐单独查询，套餐汇总不写入今日曲线。豆包和百度千帆的可用来源见[套餐与网页](Plans.md)。

**DeepSeek** 合并 Harness、转发、导入和 Claude Code 中可识别的调用。旧版保存的平台日汇总继续参与对账，Build 25 不再通过网页获取新用量。相同响应 ID 只算一次。没有共同编号时，按[合计规则](DeepSeek.md#合计规则)对账。切换过模型的会话可能混合其他模型。超长日志只读有界的末尾部分，没有可读快照时可能缺少早期用量。

**Harness 分支**只统计能确认属于分支的新用量。新版从最后一个标有 `inherited: true` 的 `session/end-seed` 之后开始，旧版按 `seedLength` 划分。跳过继承边界不明、事件序号中断的分支，以及分支快照和子代理。分支只更新 Token 统计，不新增任务日志或触发刘海提醒。

## 怎么读这些指标

- **缓存命中率**等于命中输入总数除以有缓存计数的输入总数。两次请求分别命中 90/100 和 0/900，合计为 9%。输出不参与分母。单列的缓存写入计入输入和未命中。没有可计算样本时显示横线。
- **输入与输出**仅在可分解时展示。账户总量、旧版会话汇总或普通聊天换算可能只有总数。
- **任务平均消耗**以任务 Token 总数除以从开始到结束的秒数，单位为 `tok/s`。包括输入、输出以及工具和等待时间，无法单独衡量模型的输出速度。缺少可靠时间或用量、只有窗口或网页状态、普通聊天按额度换算时，省略速率。

## 数据目录和限制

指定了自定义目录时，星轨进程需能看到相同的 `GROK_HOME`、`KIMI_CODE_HOME`、`MINIMAX_DATA_DIR`、`MAVIS_DATA_DIR` 或 `DSH_HOME`。从 Finder 启动的应用通常看不到终端中临时设置的变量。

本机读取器在后台读取日志或只读数据库。用量索引保存计数和去重所需的信息，不保存对话正文。日志过大、损坏、被截断或格式变化时可能跳过部分记录。没有稳定编号时，时间、模型和计数完全相同的独立记录可能合并。不同来源未提供共同请求编号时，按时间段择大合并仍可能少计独立请求，跨时段结算也可能重复。
