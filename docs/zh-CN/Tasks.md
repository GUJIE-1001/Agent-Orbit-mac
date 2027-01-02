[English](../Tasks.md) · **简体中文**

[← 服务与用量](Plans.md)

# 刘海提醒与任务日志

星轨检测到支持本机日志的客户端时会自动同步。可在「概览」顶部点 **＋** 选择额度来源或停用服务。DeepSeek Harness 和 Kimi Work 已结束的历史任务会静默补记，只有新任务触发提醒。

任务完成或异常时，刘海会显示约 6 秒。需要授权或等待回答时会显示约 10 秒，收起后保留金色图标。继续执行、已回答或取消后，旧提醒会撤下。主动停止只进任务日志。面板展开时，提醒先排队，已解决的请求不会在收起后重新弹出。

点「查看」或金色图标可尝试回到对应窗口。若星轨能核验目标控件，可由你点击授权或回答。无法核验时请回原端处理。纯命令行任务没有可确认的窗口时，请在原终端处理。多个同名任务只能按状态、时间和用量区分。

### 单次用量明细

在「任务」页点任务行或右箭头查看本轮的输入、输出、缓存命中与未命中、模型调用次数及可识别的子任务数。点左侧图标仍可尝试打开原客户端。点明细框外或右上角的关闭按钮返回列表。

输入已经包含缓存命中。Codex 按账本已去重的文件清单核对主会话和相关子会话。只合并同一根任务的计数，各文件的分项必须与原总账吻合。重复派发到同一份子会话只计一次，仅读到派发事件时按关联标识去重。Claude Code 和 Antigravity 明细按需从本机会话读取。压缩归档、单份超过 512 MiB 或已被移走的文件、单轮关联超过 128 份日志时可能只有总量。缺少分项或无法核对时显示「—」。其他客户端从可用的轮次记录读取计数，旧的仅总量记录可能没有明细。查看明细不会修改账本。

## 哪些客户端能自动识别

下表列的是星轨已经接入的信号。日志或控件缺失、版本变化、文件被轮转、超出读取范围、程序未运行或没有权限时可能漏报。表格中的支持情况来自模拟记录和控件测试，尚未用各家真实账号逐项验证。

| 客户端 | 完成与异常 | 权限与等待回答 | 单次 Token |
|---|---|---|---|
| Claude Code | 识别用户输入、最终回复停止原因、中断和错误。忽略工具结果及独立子会话的完成事件 | 主会话 AskUserQuestion 与对应工具结果，权限依赖可读的桌面控件 | 按助手消息编号合并增量和重复快照 |
| Antigravity | 读取本机用户轮次和模型步骤，优先使用可关联的会话运行状态。缺少会话目录状态时，无法区分所有中间步骤与最终回复 | 仅有明确工具提问标志时可用 | 同一步骤仅计最后一次有效的 Gemini 计数 |
| CodeBuddy / WorkBuddy | 按用户输入归组，读取轮次结束记录、明确停止原因或最后一条已完成的助手回复。仅有 IDE 汇总或旧版数据库时不提醒 | 依赖可关联的提问工具及返回事件。普通工具调用不视作授权请求 | 计入能关联到该轮的工具与助手用量，按消息编号去重 |
| Kimi Work | 按本机桌面日志中的任务开始、完成、失败或取消事件识别 | 依赖可识别的桌面授权和问答控件 | 完成事件明确提供计数时显示，缺失时留空 |
| [Kimi Code](https://github.com/MoonshotAI/kimi-code/blob/main/packages/agent-core-v2/src/wire/v1x/loopRecords.ts) | 主会话的结束原因 | [审批和提问的请求及解除](https://github.com/MoonshotAI/kimi-code/blob/main/packages/agent-core-v2/src/features/interaction/interactionOps.ts) | 仅合计本轮用量，排除预测和会话级记录 |
| [Qwen Code](https://github.com/QwenLM/qwen-code/blob/main/packages/core/src/services/chatRecordingService.ts) | 轮次结果，或明确的完成检查点 | 工具结果必须明确记录等待审批。能关联到提问工具时显示等待回答 | 按本轮助手消息去重，优先使用总量 |
| [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness/blob/master/packages/session/session-persistence-jsonl/README.md) | 读取明文或 Zstd 压缩的主会话日志 | [权限请求](https://github.com/deepseek-ai/deepseek-harness/blob/master/packages/interaction/user-approval/src/index.ts)、[问答工具](https://github.com/deepseek-ai/deepseek-harness/blob/master/packages/interaction/user-questions/src/projection.ts)及其结果 | 按本轮助手回复和重试记录合计，无法确认完整用量时留空 |
| [MiniMax Code](https://github.com/MiniMax-AI/minimax-code/blob/main/packages/local-runtime-v2/src/infra/db/schema/turn.ts) | v2 本机数据库中的轮次状态 | 读取同步问答。权限需要桌面窗口提供可识别的控件 | 按会话和轮次编号匹配用量表 |
| [Grok Build](https://github.com/xai-org/grok-build/blob/main/crates/codegen/xai-grok-shell/src/extensions/notification.rs) | 明确的轮次结束与停止原因 | 编程日志缺少等待事件。依赖桌面控件或调用方上报 | 结束记录携带的用量，或结束时间唯一匹配的完整账本行 |
| [智谱 ZCode](https://github.com/zai-org/ZCode/blob/main/apps/zcode-cli/packages/adapters/src/storage/session-store/schema.baseline.sql) | 主会话用量表中的轮次状态 | 依赖桌面控件或调用方上报 | 读取该轮记录的总量 |
| 豆包、腾讯混元、百度千帆及其他普通聊天 | 先观察到生成，再出现明确结束或错误状态 | 依赖桌面控件、单页授权的 Chrome 组件或调用方上报 | 只有界面明确提供单次总量或调用方上报时可见 |
| [DeepSeek API](DeepSeek.md#任务与请求提醒) | 可选逐请求提醒，或按调用方提供的任务编号归组 | 由负责工具调用和交互的应用上报 | 有明确归属的响应计数或调用方提交的总量 |

切换本机、套餐或网页额度来源不影响上述本机任务监听。

### 桌面与网页

- 桌面端需要已为星轨开启 macOS 辅助功能，并且应用名称和应用包符合已支持的客户端。只匹配明确的授权按钮组合、问题控件和状态区域。浏览器和独立终端不走桌面控件识别。
- 网页端使用[配套 Chrome 组件 1.4.4](Gemini.md)。在星轨中启用对应服务，在支持的聊天页点击扩展图标并确认，看到 **ON** 即表示已开始观察当前文档。再次点击可关闭。换页、刷新或关掉标签后需要重新开启。订阅页显示的 **OK** 只代表额度连接。
- 在 [DeepSeek 聊天页](https://chat.deepseek.com/) 可按上述步骤开启单页提醒。此操作不读取开放平台的用量或账单。Harness 和转发请求的任务记录无需 Chrome。
- 网页观察限定在允许的服务域名和顶层标签页，例如 [豆包](https://www.doubao.com/chat/)、[智谱清言](https://chatglm.cn/)、[Z.ai](https://chat.z.ai/)、[MiniMax](https://agent.minimax.cn/) 和[腾讯混元](https://hunyuan.tencent.com/)。页面须有可识别的聊天输入区和发送或停止按钮。没有出现确认框时，当前页面无法启用。点击提醒可定位仍在观察的标签页，关闭后无法恢复。
- 星轨不会根据发送按钮重新出现、余额减少、单个工具返回或普通聊天文字猜测任务已成功。仅恢复输入框时会静默移除进行中标记。某些网页和桌面客户端没有单独的状态区，因此会出现能看到进行中、看不到完成和用量的情况。

### 记录范围

「任务」页将新增服务与原有客户端按结束时间合并，两组各保留最近 32 条。显示的 Token 为可归属于该任务的总量。横线表示没有可靠数值。后到的计数可补到原记录，不再发一次完成提醒。单次用量不会叠加到已经计算过的用量趋势。客户端版本不同或只提供账户汇总时，单次明细与用量曲线可能覆盖不同范围。

新增服务仅在本机偏好设置中保存最近结束的状态、来源、时间、编号摘要和可用的计数。停用该服务会移除星轨中的对应任务记录。进行中状态和窗口定位信息只保存在内存中，连续 24 小时没有更新的进行中状态会过期。不会把对话、问题、答案、命令、文件路径或密钥写入这份任务日志。

## 给自建 Agent 或 API 客户端接入任务事件

应用包自带 `orbit-task`。以下是接入示例，实际调用需放在对应任务的生命周期回调中。每个新任务使用独立的随机编号，始终传同一个编号。已经有原生任务记录的会话请勿重复上报。

```bash
orbit="/Applications/Agent Orbit.app/Contents/MacOS/orbit-task"
job="$(uuidgen)"
"$orbit" doubao "$job" running
"$orbit" doubao "$job" permission "$(uuidgen)"
"$orbit" doubao "$job" running
"$orbit" doubao "$job" question "$(uuidgen)"
"$orbit" doubao "$job" running
"$orbit" doubao "$job" done 3472
```

- 支持 `grok`、`deepseek`、`kimi`、`minimax`、`glm`、`qwen`、`doubao`、`tencent`、`baidu`、`hermes`、`openclaw`、`opencode`、`cursor`、`copilot`。星轨须正在运行且已启用对应服务。
- 用 `running` 开始或恢复，`permission` 与 `question` 可附独立请求编号。结束时只发送一种结果，成功用 `done`，异常用 `failed`，主动取消用 `cancelled`。末尾可选数字为整次任务的 Token 总数，不是最后一条响应的用量。未知时省略。
- 编号限 1 至 96 个 ASCII 字母、数字、点、短横线或下划线。不要传入正文、文件名、命令或凭据。工具通过当前登录会话的本机消息端口发送状态，其他同一用户进程也可能提交格式正确的事件。收到提醒后请回到原客户端核对。未使用 `--wait` 的状态事件不接收决定或回答。
- 返回码 0 表示上报被接收，64 表示参数有误，69 表示找不到运行中的星轨，75 表示未收到回复，77 表示服务未启用或消息被拒绝。

## 全屏脉冲星河与交互请求

在独立窗口点「战报」下方的「脉冲星河」。普通窗口沿用刘海提醒。进入全屏后，红色分支表示授权，黄色表示提问，绿色光点可返回原客户端验收。红黄交替提示异常或额度用尽。按 Esc 返回。每次操作都要由你点击确认。

自建 CLI 可主动等待回复。下面两行演示独立请求。标题只写无敏感信息的短句，选项用竖线分隔，最多三个。超时后应停止操作，不能按同意处理。

```sh
orbit="/Applications/Agent Orbit.app/Contents/MacOS/orbit-task"
"$orbit" claude "$(uuidgen)" permission --wait --title "Run the local tests?"
"$orbit" codex "$(uuidgen)" question --wait --title "Choose a format" --options "PNG|PDF"
```
