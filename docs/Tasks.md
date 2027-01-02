[← Agent Orbit](../README.md)　·　**English** / [简体中文](zh-CN/Tasks.md)

# Task alerts and history

A completion or error banner stays in the notch for about six seconds. An approval request or question stays for about ten seconds, then leaves a gold icon until it’s handled. Click the alert or icon to return to the original app. Only you can approve a request or answer a question.

Orbit queues notices while the panel is open and drops resolved requests. Cancellations appear in the log without a completion alert. Older Harness and Kimi Work tasks are backfilled silently. If a command-line session has no identifiable window, return to its terminal.

## Inspect a task

Click a row or its arrow in **Tasks** for input, output, cache hits and misses, model calls, and identifiable subtasks. Click the app icon to switch clients. Click outside the detail view to dismiss it.

Input already includes cached tokens. Codex details reconcile parent and child sessions against the usage index. Orbit matches the root task, checks file totals, and counts repeated dispatches to a child once. Claude Code and Antigravity details load on demand. A compressed, missing, or very large file (over 512 MiB), or a turn spanning more than 128 logs, may leave only a total. A dash means no reliable breakdown. Inspecting a task never changes the usage index.

## Automatic detection

The [feature matrix](AgentCapabilities.md) separates live checks from fixture coverage. A client update, rotated file, missing permission, or unreadable control can leave gaps. Switching quota sources has no effect on local task observation.

| Client | Evidence for a task boundary or count |
| --- | --- |
| Codex | Turn IDs and terminal states. A local question and its response clear the pending alert. |
| Claude Code | User prompt and final stop reason, interruption, or error. Tool results and independent children don’t end the parent. Assistant IDs merge repeated snapshots. `AskUserQuestion` pairs with its result. |
| Antigravity | Session state when available, otherwise model steps. A step can be mistaken for a final reply. Only the last valid Gemini count per step contributes. |
| CodeBuddy / WorkBuddy | Turn end, explicit stop reason, or completed assistant reply. Tool and assistant usage is matched by ID. Older aggregate-only databases and IDE summaries lack individual turns. |
| Kimi Work | Desktop start, completion, failure, and cancellation events. Counts appear only if supplied at completion. |
| [Kimi Code](https://github.com/MoonshotAI/kimi-code/blob/main/packages/agent-core-v2/src/wire/v1x/loopRecords.ts) | Main-session stop reason and paired [interaction events](https://github.com/MoonshotAI/kimi-code/blob/main/packages/agent-core-v2/src/features/interaction/interactionOps.ts). Predictions and session-wide totals are excluded. |
| [Qwen Code](https://github.com/QwenLM/qwen-code/blob/main/packages/core/src/services/chatRecordingService.ts) | Turn result or final checkpoint. Approvals require an explicit wait state. Deduplicated assistant messages supply usage. |
| [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness/blob/master/packages/session/session-persistence-jsonl/README.md) | Plain or Zstd main-session events, [permissions](https://github.com/deepseek-ai/deepseek-harness/blob/master/packages/interaction/user-approval/src/index.ts), and [questions](https://github.com/deepseek-ai/deepseek-harness/blob/master/packages/interaction/user-questions/src/projection.ts). Replies and retries count only when totals can be reconciled. |
| [MiniMax Code](https://github.com/MiniMax-AI/minimax-code/blob/main/packages/local-runtime-v2/src/infra/db/schema/turn.ts) | v2 database turn state, synchronized questions, and session/turn IDs. Approval depends on desktop controls. |
| [Grok Build](https://github.com/xai-org/grok-build/blob/main/crates/codegen/xai-grok-shell/src/extensions/notification.rs) | Turn end and stop reason. Uses the final count or a unique usage record at that time. Wait states need a desktop control or explicit event. |
| [ZCode](https://github.com/zai-org/ZCode/blob/main/apps/zcode-cli/packages/adapters/src/storage/session-store/schema.baseline.sql) | Main-session turn state and recorded total. Wait states need a desktop control or explicit event. |
| Doubao, Hunyuan, Qianfan, and other supported chats | Generation followed by an explicit terminal state. Per-task counts require a visible total or caller report. |
| [DeepSeek API](DeepSeek.md#request-and-task-alerts) | Opt-in request alerts or caller-defined groups. The calling app reports prompts and permissions. |

## Desktop and browser alerts

Desktop detection requires Accessibility permission and a recognized client. Orbit looks for specific control combinations and status regions. Terminals and browsers use separate integrations.

In [Chrome companion 1.4.4](Gemini.md), enable the service in Orbit, click the extension on a supported chat page, then confirm. **ON** means observation is active for this document. Click again to stop. Navigation, reload, or closing the tab ends observation. **OK** on a subscription page means only that the quota page is connected.

Examples include [DeepSeek Chat](https://chat.deepseek.com/), [Doubao](https://www.doubao.com/chat/), [Zhipu](https://chatglm.cn/), [Z.ai](https://chat.z.ai/), [MiniMax](https://agent.minimax.cn/), and [Hunyuan](https://hunyuan.tencent.com/). The top-level page must expose a recognized input and send or stop control. Without a confirmation prompt the page isn’t eligible. Returning to a tab works only while it’s observed. DeepSeek chat alerts don’t read platform billing.

A returning send button, balance decrease, tool result, or text in a reply cannot establish success. When only the input returns, Orbit silently clears the running indicator.

## Retention

Tasks from the original clients and newer integrations share a timeline sorted by end time, with up to 32 recent entries per group. Late counts update the existing row without another alert or another addition to the usage chart.

For newer integrations, local preferences retain final status, source, time, an ID digest, and available counts. Disabling the service removes these entries. Active states and window locations stay in memory and expire after 24 hours without an update. This journal excludes chat text, prompts, answers, commands, paths, and keys.

## Report events from your own client

The app includes `orbit-task`. Call it from the corresponding lifecycle hooks, with one new random ID per task. Skip sessions that already have native tracking. This example illustrates a task that pauses twice before reporting a total of 3,472 tokens.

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

- Orbit must be running with the service enabled. Supported IDs are `grok`, `deepseek`, `kimi`, `minimax`, `glm`, `qwen`, `doubao`, `tencent`, `baidu`, `hermes`, `openclaw`, `opencode`, `cursor` and `copilot`.
- Use `running` to start or resume. A `permission` or `question` event may include a fresh request ID. End once with `done`, `failed`, or `cancelled`. The optional final number covers the entire task. Omit it if unknown.
- IDs accept 1–96 ASCII letters, digits, periods, hyphens, or underscores. Never send message bodies, filenames, commands, or credentials. Other processes in the same user session can submit well-formed events to this local port. Always check the original client.
- Exit codes are `0` for accepted, `64` for invalid arguments, `69` for app unavailable, `75` for no reply, and `77` for disabled service or rejected message.

## Full-screen Pulse Galaxy and interactive requests

Open Pulse Galaxy below Recap. The window keeps notch alerts. In full screen, red branches indicate permissions and yellow branches indicate questions. Click a green light to review completed work. Alternating red and yellow indicates failure or an exhausted quota. Press Esc to return. Every decision requires your click.

An opt-in CLI hook can wait for a reply. The examples below are separate requests. Keep titles short and free of private information. Separate up to three options with a vertical bar. Stop on timeout. A timeout never grants permission.

```sh
orbit="/Applications/Agent Orbit.app/Contents/MacOS/orbit-task"
"$orbit" claude "$(uuidgen)" permission --wait --title "Run the local tests?"
"$orbit" codex "$(uuidgen)" question --wait --title "Choose a format" --options "PNG|PDF"
```
