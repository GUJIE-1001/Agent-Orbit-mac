[English](../DeepSeek.md) · **简体中文**

[← 返回 Agent Orbit](../../README.zh-CN.md)

# DeepSeek API 余额、Token 与缓存

在「Token → DeepSeek → 全部」查看合计。安装了 DeepSeek Harness 时，星轨会自动读取[本机历史](LocalUsage.md)，不需要 Key 或转发。在「概览 → ＋ → DeepSeek → 套餐 / API」可查询余额、导入平台用量账单或添加转发。切换模式不改变合计的来源。

## 哪些数据可以自动记录

| 用法 | 可用数据 | 需要的操作 |
|---|---|---|
| DeepSeek Harness | 本机保留的历史和新增用量、可核对的缓存及主任务 | 启用 DeepSeek 服务并保留会话文件 |
| Claude Code 调用 DeepSeek | 本机日志里可识别的模型调用 | 启用 DeepSeek 服务并保留 Code 日志 |
| 其他 API 客户端 | 经过本机转发的后续调用，响应中需有用量 | 选择[本机转发](#自动统计后续-api-请求)，或[导入已有响应](#导入逐次-api-响应) |
| 其他设备或未留本机记录的调用 | [用量账单](#导入平台用量账单)覆盖的日期和缓存分项 | 导出后手动导入 |
| 只配置 API Key | 可用余额和当日余额变化 | 在「套餐 / API」管理 Key |

### 旧版账本

Build 25 已移除应用内登录和 Chrome 开放平台用量读取。旧版在用量页打开时能读到部分历史，关页后的自动更新未能可靠通过平台验证。升级后星轨保留旧版已经保存的平台日汇总，按原账单日期只读计入合计，不再通过网页补齐或刷新。日汇总无法还原单次任务和每小时明细。

[Chrome 组件 1.4.4](Gemini.md#从旧版扩展更新) 不再申请开放平台站点权限。只使用上表的功能无需安装扩展。若在 `chat.deepseek.com` 主动开启[网页任务提醒](Tasks.md#桌面与网页)，星轨只接收当前对话页的状态和可选的单次计数，不读取 API 账单。

### 合计规则

相同响应 ID 只算一次。Harness 每笔按结算时间归入对应小时，任务日志仍按整轮合计。Harness 和 API 明细可能缺少共同编号，同一小时先保留较大一方，再和相应时段的账单或旧版平台日汇总取较大值。能确认通过 Harness 调用其他模型的部分单独计入同一栏。独立请求落在同一时段时可能少计，同一请求在不同来源跨时段结算时可能重复。不同账号的记录也可能合并。

## 查询余额

点「管理 Key」添加自己的 DeepSeek API Key，再点刷新。密钥保存在 macOS 钥匙串中，星轨只用它向 DeepSeek [查询余额](https://api-docs.deepseek.com/zh-cn/api/get-user-balance/)。可用余额已包含充值和有效赠金，无需再相加。按量计费余额没有会员重置倒计时。这个接口不提供历史 Token 明细。

「今日消费」按同一凭据、同一币种在本机自然日内相邻读数的余额下降估算。首次读取仅建立基线。充值或余额上升不会作为消费，换日或更换密钥不会跨期抵扣。没有当日有效差值时不显示金额。赠金到期、其他设备用量和两次查询之间的充值会影响准确性，实际账单以平台为准。金额不用于倒推 Token 或缓存命中率。

[桌面额度识别](Plans.md#自动识别桌面额度)仅在客户端显示明确控件时生效。开放平台余额接口没有五小时或周订阅窗口，也不能凭余额判断会员等级。

## 导入平台用量账单

1. 在 [DeepSeek 开放平台](https://platform.deepseek.com/usage)选择要核对的日期范围，导出用量。点星轨中的「导入用量」，选择原始 ZIP 或其中的 `amount-*.csv`。只有金额的 `cost-*.csv` 无法计算 Token。
2. 星轨会汇总文件中所有模型和密钥的用量。服务详情显示合并后的输入、输出、命中、未命中与命中率。点「用量趋势」查看全部或指定时段。
3. 每次导入平台账单都会替换上一份账单。要跨月查看，请一次导出所需区间。同一小时或同一天同时有账单和明细时，星轨取两者中较大的合计，避免重复相加。其他时间的记录继续计入。不同账号或覆盖范围不一致时，合计可能不完整。

支持包含 `type`、`amount` 以及 `start_time_iso` 和 `end_time_iso` 的 UTF-8 用量表，也识别旧版 `utc_date`。ZIP 根目录应只有一份用量表和可选的费用表。文件及解压后的表分别不超过 32 MiB。按小时导出的记录转换至本地时间，日汇总按账单日期入账。只有日汇总时，今天的总量可见，小时曲线不分摊这部分用量。混合粒度文件按天统计，同一天优先用日汇总。

## 自动统计后续 API 请求

使用 Claude Code 的用户可以先直接查看「套餐 / API」。星轨会将日志中模型名以 `deepseek-` 开头、包含输入输出计数的调用归到 DeepSeek。其他名称或模型别名可能无法识别。该功能沿用 Claude Code 的本机索引，任务仍显示在 Claude Code 中。停用 DeepSeek 服务时，用量仍跟随 Claude Code。使用其他客户端时，可选择下面的本机转发。

1. 点「开启本机转发」。确认星轨已经显示本机地址后，再修改客户端的 Base URL。端口占用或连接失败时保留官方地址。
2. 在当前 Mac 的 API 客户端里使用下表对应的地址，继续使用客户端自己的 DeepSeek API Key。转发器不会替应用填入钥匙串中的密钥。
3. 在该客户端正常使用 DeepSeek。响应完成后，回到「服务与用量」查看输入缓存命中、未命中和累计 Token。点「用量趋势」切换统计区间。
4. 停用前先把客户端改回官方地址，再关闭转发或退出星轨。正在处理的请求会随转发停止而中断。**星轨未运行、未确认端口已就绪或端口被其他程序占用时，不要向本机地址发送密钥。**

| 客户端协议 | 本机 Base URL | 恢复时使用的官方 Base URL |
|---|---|---|
| OpenAI Chat Completions 或 Responses | `http://127.0.0.1:48921/v1` | `https://api.deepseek.com` |
| Anthropic Messages | `http://127.0.0.1:48921/anthropic` | `https://api.deepseek.com/anthropic` |

本机这段连接通过回环地址使用 HTTP。转发器只监听 `127.0.0.1`，上游固定为 `https://api.deepseek.com`，禁止重定向。密钥、请求和回复经过星轨的内存。用量账本只保存响应 ID 的摘要、时间和计数，不保存密钥或对话正文。不同客户端和不同密钥经过这个地址的用量会合并，可能与上方查余额的账号不同。请只在受信任的本机环境使用。

支持非流式 JSON 和流式 SSE 响应。客户端须使用 HTTP/1.1，发送带 Content-Length 的未压缩 JSON，单次请求最多 32 MiB，同时最多 8 个连接。支持模型列表查询。网页跨域请求、请求分块传输、WebSocket、文件上传及其他接口不在支持范围内。请求中断、缺少最终用量、单个 SSE 行或非流式响应超过 16 MiB 时可能无法计数。

## 任务与请求提醒

- **一次请求就完成一次工作**　开启本机转发时，勾选「每次 API 请求结束时提醒并记录用量」。转发器会把生成请求标为「请求完成」「请求异常」或「已停止」。模型列表查询不参与。这个选项默认关闭，变更时请先按上面的步骤安全停止转发，再重新开启。客户端也能对单个生成请求设置本机请求头 `X-Agent-Orbit-Task: single`。
- **一次任务要调用多次模型**　使用[本机任务接口](Tasks.md#给自建-agent-或-api-客户端接入任务事件)以 `deepseek` 和新的任务编号上报 `running`。通过转发器发出每次请求时，将 `X-Agent-Orbit-Task` 设为该编号。所有请求都结束后，按任务结果上报 `done`、`failed` 或 `cancelled`。等待期间可上报 `permission` 或 `question`，处理后用 `running` 恢复。
- 编号头只在本机使用，会在发往 DeepSeek 之前移除。编号不要使用保留值 `single`。分组时按响应 ID 去重。缺少任何一次响应的可用计数、请求尚未结束、星轨中途退出或重启转发，都可能导致无法计算整次用量。调用方可在结束事件中直接提供准确总数，优先使用这个值。请为同一任务的所有请求都带上编号，漏标的调用无法归入该任务。
- 普通转发仍保留原来的用量与命中率统计。API Key、余额和账单没有权限请求、问答或任务边界信息。「清空」只针对用量账本，任务记录可通过停用服务移除。

## 导入逐次 API 响应

点「导入用量」，选择包含响应 ID、时间和用量的 JSON 对象、数组或 JSONL 文件，最多 32 MiB。只需保留如下字段。示例为模拟记录。

```json
{"id":"demo-chat-001","created":1798761600,"usage":{"prompt_tokens":1000,"completion_tokens":120,"total_tokens":1120,"prompt_cache_hit_tokens":800,"prompt_cache_miss_tokens":200}}
```

这次调用共 1,120 Token，输入缓存命中率为 80%。相同响应 ID 在转发、导入和可识别的 Claude Code 记录中只记一次。若客户端重写 ID，则可能无法去重。记录按响应时间归档，示例的日期是 2027 年 1 月 1 日 UTC。查看早期记录时请切换到相应时间范围。

## 保存与清空

账单汇总、逐次导入及转发计数保存到 `~/Library/Application Support/Agent Island/usage-v3.sqlite`。**在「套餐 / API」点「清空」并确认后，上述记录和旧版平台日汇总都会永久移除。** 外部文件、Harness 和 Claude Code 本机日志及钥匙串里的密钥仍保留。本机日志里的用量仍会显示。要删除密钥，请用「管理 Key → 删除密钥」。

## 缓存命中率怎么算

一个时间段内的命中率 = 命中输入 Token 总和 ÷（命中输入 Token 总和 + 未命中输入 Token 总和）。按输入量加权，输出不参与计算。缺少缓存字段的响应只贡献总 Token。没有可计算的样本时显示横线。

- [Chat Completions](https://api-docs.deepseek.com/zh-cn/api/create-chat-completion/) 读取 `prompt_cache_hit_tokens` 和 `prompt_cache_miss_tokens`，也识别 `prompt_tokens_details.cached_tokens`。
- [Responses](https://api-docs.deepseek.com/zh-cn/guides/responses_api/) 以 `input_tokens` 为总输入，读取 `input_tokens_details.cached_tokens`。
- [Anthropic Messages](https://api-docs.deepseek.com/zh-cn/guides/anthropic_api/) 将常规输入、缓存读取和缓存写入相加作为总输入。流式请求只取最后的用量快照。
